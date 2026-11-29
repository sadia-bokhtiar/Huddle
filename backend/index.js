require('dotenv').config();
const express = require('express');
const cors = require('cors');
const bcrypt = require('bcrypt');
const jwt = require('jsonwebtoken');
const { randomInt } = require('crypto');
const pool = require('./db');
const { sendVerificationCode } = require('./mailer');

const app = express();
app.use(cors());
app.use(express.json());

// ---------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------

function makeToken(userId) {
  return jwt.sign({ userId }, process.env.JWT_SECRET, { expiresIn: '7d' });
}

function auth(req, res, next) {
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : null;
  if (!token) return res.status(401).json({ error: 'Not logged in' });
  try {
    req.userId = jwt.verify(token, process.env.JWT_SECRET).userId;
    next();
  } catch {
    res.status(401).json({ error: 'Invalid or expired token' });
  }
}

// ---------------------------------------------------------------
// Email verification codes
// ---------------------------------------------------------------

const CODE_TTL_MIN = 10;          // a code works for 10 minutes
const RESEND_COOLDOWN_SEC = 60;   // at most one new code per minute
const MAX_ATTEMPTS = 5;           // wrong guesses allowed per code

// Creates a new 6-digit code, stores only its hash, and emails the code.
// Returns { sent: false, waitSeconds } if a code was sent too recently.
async function issueEmailCode(userId, email) {
  const [recent] = await pool.query(
    `SELECT TIMESTAMPDIFF(SECOND, last_sent_at, NOW()) AS secs
       FROM verification_codes
      WHERE user_id = ? AND channel = 'email'`,
    [userId]
  );
  if (recent[0] && recent[0].secs < RESEND_COOLDOWN_SEC) {
    return { sent: false, waitSeconds: RESEND_COOLDOWN_SEC - recent[0].secs };
  }

  const code = String(randomInt(100000, 1000000)); // cryptographically random
  const hash = await bcrypt.hash(code, 8);

  await pool.query(
    `INSERT INTO verification_codes
       (user_id, channel, code_hash, expires_at, attempts, last_sent_at)
     VALUES (?, 'email', ?, DATE_ADD(NOW(), INTERVAL ? MINUTE), 0, NOW())
     ON DUPLICATE KEY UPDATE
       code_hash = VALUES(code_hash),
       expires_at = VALUES(expires_at),
       attempts = 0,
       last_sent_at = NOW()`,
    [userId, hash, CODE_TTL_MIN]
  );

  try {
    await sendVerificationCode(email, code);
  } catch (err) {
    // Email failed: drop the code so the user can retry immediately
    await pool.query(
      "DELETE FROM verification_codes WHERE user_id = ? AND channel = 'email'",
      [userId]
    );
    throw err;
  }

  return { sent: true };
}

app.get('/', (req, res) => {
  res.json({ message: 'Huddle backend is running' });
});

// ---------------------------------------------------------------
// Auth
// ---------------------------------------------------------------

app.post('/register', async (req, res) => {
  const { huddleId, displayName, email, password } = req.body;

  if (!huddleId || !displayName || !email || !password) {
    return res.status(400).json({ error: 'All fields are required' });
  }
  if (!/^[a-z0-9_]{3,20}$/.test(huddleId)) {
    return res.status(400).json({ error: 'Invalid Huddle ID' });
  }
  if (!email.includes('@')) {
    return res.status(400).json({ error: 'Invalid email' });
  }
  if (password.length < 6) {
    return res.status(400).json({ error: 'Password too short' });
  }

  const cleanEmail = email.trim().toLowerCase();

  try {
    const hash = await bcrypt.hash(password, 10);
    const [result] = await pool.query(
      'INSERT INTO users (huddle_id, display_name, email, password_hash) VALUES (?, ?, ?, ?)',
      [huddleId, displayName.trim(), cleanEmail, hash]
    );

    // The account exists but stays unverified: no token until the code is entered
    let emailSent = true;
    try {
      await issueEmailCode(result.insertId, cleanEmail);
    } catch (mailErr) {
      console.error('Could not send verification email:', mailErr.message);
      emailSent = false;
    }

    res.status(201).json({ needsVerification: true, email: cleanEmail, emailSent });
  } catch (err) {
    if (err.code === 'ER_DUP_ENTRY') {
      const field = err.sqlMessage.includes('huddle_id') ? 'Huddle ID' : 'Email';
      return res.status(409).json({ error: `${field} is already taken` });
    }
    console.error(err);
    res.status(500).json({ error: 'Server error' });
  }
});

// Step 2 of sign-up: the user types the 6-digit code from the email
app.post('/verify-email', async (req, res) => {
  const email = String(req.body?.email || '').trim().toLowerCase();
  const code = String(req.body?.code || '').trim();

  if (!email || !/^\d{6}$/.test(code)) {
    return res.status(400).json({ error: 'Enter the 6-digit code' });
  }

  try {
    const [users] = await pool.query(
      'SELECT user_id, huddle_id, display_name, email_verified FROM users WHERE email = ?',
      [email]
    );
    const user = users[0];
    if (!user) {
      return res.status(400).json({ error: 'Invalid or expired code' });
    }
    if (user.email_verified) {
      return res.status(400).json({ error: 'Email already verified. Please sign in.' });
    }

    const [rows] = await pool.query(
      `SELECT code_hash, attempts, (expires_at > NOW()) AS still_valid
         FROM verification_codes
        WHERE user_id = ? AND channel = 'email'`,
      [user.user_id]
    );
    const saved = rows[0];

    if (!saved || !saved.still_valid) {
      return res.status(400).json({ error: 'Code expired. Request a new one.' });
    }
    if (saved.attempts >= MAX_ATTEMPTS) {
      return res
        .status(429)
        .json({ error: 'Too many wrong attempts. Request a new code.' });
    }

    const ok = await bcrypt.compare(code, saved.code_hash);
    if (!ok) {
      await pool.query(
        "UPDATE verification_codes SET attempts = attempts + 1 WHERE user_id = ? AND channel = 'email'",
        [user.user_id]
      );
      return res.status(400).json({ error: 'Wrong code. Try again.' });
    }

    await pool.query('UPDATE users SET email_verified = 1 WHERE user_id = ?', [
      user.user_id,
    ]);
    await pool.query(
      "DELETE FROM verification_codes WHERE user_id = ? AND channel = 'email'",
      [user.user_id]
    );

    res.json({
      token: makeToken(user.user_id),
      user: {
        userId: user.user_id,
        huddleId: user.huddle_id,
        displayName: user.display_name,
      },
    });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'Server error' });
  }
});

app.post('/resend-code', async (req, res) => {
  const email = String(req.body?.email || '').trim().toLowerCase();
  if (!email) return res.status(400).json({ error: 'Email required' });

  try {
    const [users] = await pool.query(
      'SELECT user_id, email_verified FROM users WHERE email = ?',
      [email]
    );
    const user = users[0];

    // Same answer whether or not the account exists, so emails cannot be probed
    if (!user || user.email_verified) return res.json({ ok: true });

    const result = await issueEmailCode(user.user_id, email);
    if (!result.sent) {
      return res.status(429).json({
        error: `Please wait ${result.waitSeconds}s before requesting a new code`,
        waitSeconds: result.waitSeconds,
      });
    }
    res.json({ ok: true });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'Could not send the email. Try again.' });
  }
});

// Step 1 of EVERY sign-in: check email + password, then email a 6-digit code.
// No JWT token is given here. The token comes from /verify-login-code.
app.post('/login', async (req, res) => {
  const email = String(req.body?.email || '').trim().toLowerCase();
  const password = req.body?.password;

  if (!email || !password) {
    return res.status(400).json({
      error: 'Email and password required',
    });
  }

  try {
    const [rows] = await pool.query(
      `SELECT user_id, huddle_id, display_name, email,
              email_verified, password_hash
         FROM users WHERE email = ?`,
      [email]
    );

    const user = rows[0];
    const ok = user && (await bcrypt.compare(password, user.password_hash));

    if (!ok) {
      return res.status(401).json({
        error: 'Invalid email or password',
      });
    }

    // Email not verified: keep the original signup verification flow.
    if (!user.email_verified) {
      try {
        const result = await issueEmailCode(user.user_id, user.email);

        if (!result.sent) {
          return res.status(429).json({
            error: `Please wait ${result.waitSeconds}s before requesting a new code`,
            needsVerification: true,
            email: user.email,
          });
        }
      } catch (mailErr) {
        console.error('Could not send verification email:', mailErr.message);
        return res.status(500).json({
          error: 'Could not send verification email. Please try again.',
        });
      }

      return res.status(403).json({
        error: 'Please verify your email to continue',
        needsVerification: true,
        email: user.email,
      });
    }

    // Email already verified: send a fresh login OTP.
    let result;
    try {
      result = await issueEmailCode(user.user_id, user.email);
    } catch (mailErr) {
      console.error('Could not send sign-in code:', mailErr.message);
      return res.status(500).json({
        error: 'Could not send the sign-in code. Please try again.',
      });
    }

    if (!result.sent) {
      return res.status(429).json({
        error: `Please wait ${result.waitSeconds}s before requesting a new code`,
        waitSeconds: result.waitSeconds,
      });
    }

    // No JWT token until the login OTP is verified.
    return res.json({
      needsLoginVerification: true,
      email: user.email,
      message: 'A login verification code has been sent to your email.',
    });
  } catch (err) {
    console.error('Login error:', err);
    res.status(500).json({ error: 'Server error' });
  }
});

// Step 2 of every sign-in: the user types the code from the email -> token
app.post('/verify-login-code', async (req, res) => {
  const email = String(req.body?.email || '').trim().toLowerCase();
  const code = String(req.body?.code || '').trim();

  if (!email || !/^\d{6}$/.test(code)) {
    return res.status(400).json({
      error: 'Enter the 6-digit code',
    });
  }

  try {
    const [users] = await pool.query(
      `SELECT user_id, huddle_id, display_name, email_verified
         FROM users WHERE email = ?`,
      [email]
    );

    const user = users[0];

    if (!user || !user.email_verified) {
      return res.status(400).json({
        error: 'Invalid login verification request',
      });
    }

    const [rows] = await pool.query(
      `SELECT code_hash, attempts, (expires_at > NOW()) AS still_valid
         FROM verification_codes
        WHERE user_id = ? AND channel = 'email'`,
      [user.user_id]
    );

    const saved = rows[0];

    if (!saved || !saved.still_valid) {
      return res.status(400).json({
        error: 'Code expired. Please sign in again.',
      });
    }

    if (saved.attempts >= MAX_ATTEMPTS) {
      return res.status(429).json({
        error: 'Too many wrong attempts. Please sign in again.',
      });
    }

    const ok = await bcrypt.compare(code, saved.code_hash);

    if (!ok) {
      await pool.query(
        `UPDATE verification_codes
            SET attempts = attempts + 1
          WHERE user_id = ? AND channel = 'email'`,
        [user.user_id]
      );

      return res.status(400).json({
        error: 'Wrong code. Try again.',
      });
    }

    // One-time use: remove the code after successful verification.
    await pool.query(
      `DELETE FROM verification_codes
        WHERE user_id = ? AND channel = 'email'`,
      [user.user_id]
    );

    return res.json({
      token: makeToken(user.user_id),
      user: {
        userId: user.user_id,
        huddleId: user.huddle_id,
        displayName: user.display_name,
      },
    });
  } catch (err) {
    console.error('Login OTP verification error:', err);
    res.status(500).json({ error: 'Server error' });
  }
});

app.get('/me', auth, async (req, res) => {
  const [rows] = await pool.query(
    'SELECT user_id, huddle_id, display_name, email FROM users WHERE user_id = ?',
    [req.userId]
  );
  if (!rows[0]) return res.status(404).json({ error: 'User not found' });
  res.json(rows[0]);
});

// Real-time Huddle ID check (UX hint only: the UNIQUE constraint is the real guard)
app.get('/check-huddle-id/:huddleId', async (req, res) => {
  const { huddleId } = req.params;

  if (!/^[a-z0-9_]{3,20}$/.test(huddleId)) {
    return res.json({ available: false, reason: 'invalid' });
  }

  try {
    const [rows] = await pool.query(
      'SELECT 1 FROM users WHERE huddle_id = ? LIMIT 1',
      [huddleId]
    );
    res.json({ available: rows.length === 0 });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'Server error' });
  }
});

// ---------------------------------------------------------------
// Posts
// ---------------------------------------------------------------

// One query returns the post, its author, the reaction/comment counts and
// the current user's own reaction. First "?" = current user id.
const POST_SELECT = `
  SELECT p.post_id, p.content, p.image_url, p.created_at,
         u.user_id AS author_id, u.huddle_id, u.display_name,
         (SELECT COUNT(*) FROM reactions r
            WHERE r.post_id = p.post_id AND r.type = 'like')    AS like_count,
         (SELECT COUNT(*) FROM reactions r
            WHERE r.post_id = p.post_id AND r.type = 'dislike') AS dislike_count,
         (SELECT COUNT(*) FROM comments c
            WHERE c.post_id = p.post_id)                        AS comment_count,
         (SELECT r.type FROM reactions r
            WHERE r.post_id = p.post_id AND r.user_id = ?)      AS my_reaction
  FROM posts p
  JOIN users u ON u.user_id = p.user_id`;

function shapePost(row) {
  return {
    postId: row.post_id,
    content: row.content,
    imageUrl: row.image_url,
    createdAt: row.created_at,
    author: {
      userId: row.author_id,
      huddleId: row.huddle_id,
      displayName: row.display_name,
    },
    likeCount: Number(row.like_count),
    dislikeCount: Number(row.dislike_count),
    commentCount: Number(row.comment_count),
    myReaction: row.my_reaction,
  };
}

// Create a post
app.post('/posts', auth, async (req, res) => {
  const raw = req.body?.content;
  const content = typeof raw === 'string' ? raw.trim() : '';

  if (!content) {
    return res.status(400).json({ error: 'Write something to share' });
  }
  if (content.length > 1000) {
    return res.status(400).json({ error: 'Post is too long (max 1000 characters)' });
  }

  try {
    const [result] = await pool.query(
      'INSERT INTO posts (user_id, content) VALUES (?, ?)',
      [req.userId, content]
    );
    const [rows] = await pool.query(`${POST_SELECT} WHERE p.post_id = ?`, [
      req.userId,
      result.insertId,
    ]);
    res.status(201).json({ post: shapePost(rows[0]) });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'Server error' });
  }
});

// Public feed, newest first, cursor pagination:
//   GET /posts?limit=10            -> first page
//   GET /posts?limit=10&before=42  -> posts older than post 42
app.get('/posts', auth, async (req, res) => {
  const limit = Math.min(Math.max(parseInt(req.query.limit, 10) || 10, 1), 50);
  const before = parseInt(req.query.before, 10);

  const params = [req.userId];
  let where = '';
  if (Number.isInteger(before)) {
    where = 'WHERE p.post_id < ?';
    params.push(before);
  }
  params.push(limit + 1); // one extra row tells us whether another page exists

  try {
    const [rows] = await pool.query(
      `${POST_SELECT} ${where} ORDER BY p.post_id DESC LIMIT ?`,
      params
    );
    const hasMore = rows.length > limit;
    const page = rows.slice(0, limit);

    res.json({
      posts: page.map(shapePost),
      hasMore,
      nextCursor: hasMore ? page[page.length - 1].post_id : null,
    });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'Server error' });
  }
});


// ---------------------------------------------------------------
// Rooms & Room Chat
// ---------------------------------------------------------------

// Create a new room
// The creator automatically becomes the host.
app.post('/rooms', auth, async (req, res) => {
  const roomName =
    typeof req.body?.roomName === 'string'
      ? req.body.roomName.trim()
      : '';

  const roomType =
    typeof req.body?.roomType === 'string'
      ? req.body.roomType.trim()
      : '';

  const description =
    typeof req.body?.description === 'string'
      ? req.body.description.trim()
      : '';

  if (!roomName || !roomType) {
    return res.status(400).json({
      error: 'Room name and room type are required',
    });
  }

  if (roomName.length > 100) {
    return res.status(400).json({
      error: 'Room name cannot exceed 100 characters',
    });
  }

  if (description.length > 255) {
    return res.status(400).json({
      error: 'Description cannot exceed 255 characters',
    });
  }

  let connection;

  try {
    connection = await pool.getConnection();
    await connection.beginTransaction();

    const [result] = await connection.query(
      `INSERT INTO rooms
        (room_name, room_type, description, created_by)
       VALUES (?, ?, ?, ?)`,
      [roomName, roomType, description || null, req.userId]
    );

    const roomId = result.insertId;

    // Add the creator as the room host
    await connection.query(
      `INSERT INTO room_members (room_id, user_id, role)
       VALUES (?, ?, 'host')`,
      [roomId, req.userId]
    );

    await connection.commit();

    res.status(201).json({
      message: 'Room created successfully',
      room: {
        roomId,
        roomName,
        roomType,
        description,
        createdBy: req.userId,
        role: 'host',
      },
    });
  } catch (err) {
    if (connection) await connection.rollback();

    console.error('Create room error:', err);

    res.status(500).json({
      error: 'Could not create room',
    });
  } finally {
    if (connection) connection.release();
  }
});


// Get all rooms where the logged-in user is a member
app.get('/rooms', auth, async (req, res) => {
  try {
    const [rows] = await pool.query(
      `SELECT
          r.room_id,
          r.room_name,
          r.room_type,
          r.description,
          r.created_by,
          r.created_at,
          rm.role,
          u.display_name AS creator_name,
          u.huddle_id AS creator_huddle_id,
          (SELECT COUNT(*)
             FROM room_members members
            WHERE members.room_id = r.room_id) AS member_count
       FROM room_members rm
       JOIN rooms r ON r.room_id = rm.room_id
       JOIN users u ON u.user_id = r.created_by
       WHERE rm.user_id = ?
       ORDER BY r.created_at DESC`,
      [req.userId]
    );

    res.json({
      rooms: rows.map((row) => ({
        roomId: row.room_id,
        roomName: row.room_name,
        roomType: row.room_type,
        description: row.description,
        createdBy: row.created_by,
        createdAt: row.created_at,
        role: row.role,
        creatorName: row.creator_name,
        creatorHuddleId: row.creator_huddle_id,
        memberCount: Number(row.member_count),
      })),
    });
  } catch (err) {
    console.error('Get rooms error:', err);

    res.status(500).json({
      error: 'Could not load rooms',
    });
  }
});


// Check whether the logged-in user belongs to a room
async function isRoomMember(roomId, userId) {
  const [rows] = await pool.query(
    `SELECT 1
       FROM room_members
      WHERE room_id = ? AND user_id = ?
      LIMIT 1`,
    [roomId, userId]
  );

  return rows.length > 0;
}


// List members for an existing room. Only members can see the member list.
app.get('/rooms/:roomId/members', auth, async (req, res) => {
  const roomId = Number(req.params.roomId);

  if (!Number.isInteger(roomId) || roomId <= 0) {
    return res.status(400).json({ error: 'Invalid room ID' });
  }

  try {
    const requesterIsMember = await isRoomMember(roomId, req.userId);
    if (!requesterIsMember) {
      return res.status(403).json({
        error: 'You are not a member of this room',
      });
    }

    const [rows] = await pool.query(
      `SELECT u.user_id, u.display_name, u.huddle_id, rm.role
         FROM room_members rm
         JOIN users u ON u.user_id = rm.user_id
        WHERE rm.room_id = ?
        ORDER BY CASE WHEN rm.role = 'host' THEN 0 ELSE 1 END,
                 u.display_name ASC`,
      [roomId]
    );

    res.json({
      members: rows.map((row) => ({
        userId: row.user_id,
        displayName: row.display_name,
        huddleId: row.huddle_id,
        role: row.role,
      })),
    });
  } catch (err) {
    console.error('Get room members error:', err);
    res.status(500).json({ error: 'Could not load room members' });
  }
});


// The room host can add an existing, verified account by Huddle ID.
app.post('/rooms/:roomId/members', auth, async (req, res) => {
  const roomId = Number(req.params.roomId);
  const rawHuddleId = req.body?.huddleId;

  if (!Number.isInteger(roomId) || roomId <= 0) {
    return res.status(400).json({ error: 'Invalid room ID' });
  }

  const huddleId = typeof rawHuddleId === 'string'
    ? rawHuddleId.trim().replace(/^@/, '').toLowerCase()
    : '';

  if (!/^[a-z0-9_]{3,20}$/.test(huddleId)) {
    return res.status(400).json({ error: 'Enter a valid Huddle ID' });
  }

  let connection;

  try {
    connection = await pool.getConnection();
    await connection.beginTransaction();

    // Lock the host's membership row while checking permissions and adding.
    const [hostRows] = await connection.query(
      `SELECT role
         FROM room_members
        WHERE room_id = ? AND user_id = ?
        FOR UPDATE`,
      [roomId, req.userId]
    );

    if (hostRows.length === 0 || hostRows[0].role !== 'host') {
      await connection.rollback();
      return res.status(403).json({
        error: 'Only the room host can add members',
      });
    }

    const [users] = await connection.query(
      `SELECT user_id, display_name, huddle_id
         FROM users
        WHERE huddle_id = ? AND email_verified = 1
        LIMIT 1`,
      [huddleId]
    );

    if (users.length === 0) {
      await connection.rollback();
      return res.status(404).json({
        error: 'No verified account found with that Huddle ID',
      });
    }

    const target = users[0];
    if (Number(target.user_id) === Number(req.userId)) {
      await connection.rollback();
      return res.status(409).json({ error: 'You are already in this room' });
    }

    const [existing] = await connection.query(
      `SELECT 1
         FROM room_members
        WHERE room_id = ? AND user_id = ?
        LIMIT 1`,
      [roomId, target.user_id]
    );

    if (existing.length > 0) {
      await connection.rollback();
      return res.status(409).json({ error: 'This person is already in the room' });
    }

    await connection.query(
      `INSERT INTO room_members (room_id, user_id, role)
       VALUES (?, ?, 'member')`,
      [roomId, target.user_id]
    );

    await connection.commit();

    res.status(201).json({
      member: {
        userId: target.user_id,
        displayName: target.display_name,
        huddleId: target.huddle_id,
        role: 'member',
      },
    });
  } catch (err) {
    if (connection) await connection.rollback();

    if (err.code === 'ER_DUP_ENTRY') {
      return res.status(409).json({ error: 'This person is already in the room' });
    }

    console.error('Add room member error:', err);
    res.status(500).json({ error: 'Could not add the member' });
  } finally {
    if (connection) connection.release();
  }
});


// Get room messages
// Example: GET /rooms/1/messages?limit=20
// Older messages: GET /rooms/1/messages?limit=20&before=50
app.get('/rooms/:roomId/messages', auth, async (req, res) => {
  const roomId = Number(req.params.roomId);

  if (!Number.isInteger(roomId) || roomId <= 0) {
    return res.status(400).json({
      error: 'Invalid room ID',
    });
  }

  const limit = Math.min(
    Math.max(parseInt(req.query.limit, 10) || 20, 1),
    50
  );

  const before = req.query.before
    ? Number(req.query.before)
    : null;

  if (
    before !== null &&
    (!Number.isInteger(before) || before <= 0)
  ) {
    return res.status(400).json({
      error: 'Invalid pagination cursor',
    });
  }

  try {
    const member = await isRoomMember(roomId, req.userId);

    if (!member) {
      return res.status(403).json({
        error: 'You are not a member of this room',
      });
    }

    let query = `
      SELECT
        m.message_id,
        m.room_id,
        m.sender_id,
        m.message_text,
        m.created_at,
        u.display_name,
        u.huddle_id
      FROM room_messages m
      JOIN users u ON u.user_id = m.sender_id
      WHERE m.room_id = ?
    `;

    const params = [roomId];

    if (before !== null) {
      query += ' AND m.message_id < ?';
      params.push(before);
    }

    query += ' ORDER BY m.message_id DESC LIMIT ?';
    params.push(limit + 1);

    const [rows] = await pool.query(query, params);

    const hasMore = rows.length > limit;
    const page = rows.slice(0, limit);

    // Return messages in chronological order
    page.reverse();

    res.json({
      messages: page.map((row) => ({
        messageId: row.message_id,
        roomId: row.room_id,
        senderId: row.sender_id,
        message: row.message_text,
        createdAt: row.created_at,
        sender: {
          userId: row.sender_id,
          displayName: row.display_name,
          huddleId: row.huddle_id,
        },
      })),
      hasMore,
      nextCursor: hasMore && page.length > 0
        ? page[0].message_id
        : null,
    });
  } catch (err) {
    console.error('Get room messages error:', err);

    res.status(500).json({
      error: 'Could not load messages',
    });
  }
});


// Send a message to a room
app.post('/rooms/:roomId/messages', auth, async (req, res) => {
  const roomId = Number(req.params.roomId);

  const rawMessage = req.body?.message;

  const message =
    typeof rawMessage === 'string'
      ? rawMessage.trim()
      : '';

  if (!Number.isInteger(roomId) || roomId <= 0) {
    return res.status(400).json({
      error: 'Invalid room ID',
    });
  }

  if (!message) {
    return res.status(400).json({
      error: 'Message cannot be empty',
    });
  }

  if (message.length > 5000) {
    return res.status(400).json({
      error: 'Message is too long (maximum 5000 characters)',
    });
  }

  try {
    const member = await isRoomMember(roomId, req.userId);

    if (!member) {
      return res.status(403).json({
        error: 'You are not a member of this room',
      });
    }

    const [result] = await pool.query(
      `INSERT INTO room_messages
        (room_id, sender_id, message_text)
       VALUES (?, ?, ?)`,
      [roomId, req.userId, message]
    );

    // Return the saved message with the sender's real identity
    const [rows] = await pool.query(
      `SELECT
          m.message_id,
          m.room_id,
          m.sender_id,
          m.message_text,
          m.created_at,
          u.display_name,
          u.huddle_id
       FROM room_messages m
       JOIN users u ON u.user_id = m.sender_id
       WHERE m.message_id = ?`,
      [result.insertId]
    );

    const row = rows[0];

    res.status(201).json({
      message: {
        messageId: row.message_id,
        roomId: row.room_id,
        senderId: row.sender_id,
        message: row.message_text,
        createdAt: row.created_at,
        sender: {
          userId: row.sender_id,
          displayName: row.display_name,
          huddleId: row.huddle_id,
        },
      },
    });
  } catch (err) {
    console.error('Send room message error:', err);

    res.status(500).json({
      error: 'Could not send message',
    });
  }
});

const PORT = process.env.PORT || 3000;

// 0.0.0.0 = accept connections from other devices on the Wi-Fi (your phone)
app.listen(PORT, '0.0.0.0', () => {
  console.log(`Huddle backend running on port ${PORT}`);
});
