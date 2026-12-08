const fs = require('fs');
const path = require('path');
require('dotenv').config({
  path: process.env.HUDDLE_ENV_FILE ||
    (fs.existsSync(path.join(__dirname, '.env'))
      ? path.join(__dirname, '.env')
      : path.join(process.cwd(), '.env')),
});
const express = require('express');
const cors = require('cors');
const bcrypt = require('bcrypt');
const jwt = require('jsonwebtoken');
const { randomInt, randomUUID, createHmac } = require('crypto');
const http = require('http');
const multer = require('multer');
const { Server } = require('socket.io');
const { buildSchema, graphql } = require('graphql');
const pool = require('./db');
const { sendVerificationCode } = require('./mailer');

const app = express();
const allowedOrigins = (process.env.CORS_ORIGINS || '')
  .split(',').map((origin) => origin.trim()).filter(Boolean);
const corsOptions = allowedOrigins.length
  ? { origin: (origin, callback) => {
      if (!origin || allowedOrigins.includes(origin)) return callback(null, true);
      callback(new Error('Origin is not allowed by Huddle CORS policy'));
    } }
  : {};
app.use(cors(corsOptions));
app.use(express.json());
const backendBuild = 'huddle-youtube-graphql-2026-12';
app.use((_req, res, next) => {
  res.setHeader('X-Huddle-Backend', backendBuild);
  next();
});
app.get('/health', async (_req, res) => {
  try {
    await pool.query('SELECT 1');
    res.json({ service: 'huddle-backend', build: backendBuild, database: 'connected' });
  } catch (err) {
    console.error('Health database check failed:', err.code || err.message);
    res.status(503).json({ service: 'huddle-backend', build: backendBuild, database: 'unavailable' });
  }
});
const mediaStreamSecret = createHmac('sha256', process.env.JWT_SECRET || '')
  .update('huddle-room-media-stream')
  .digest('hex');

const rtcIceServers = [
  { urls: 'stun:stun.l.google.com:19302' },
];
if (process.env.TURN_URL && process.env.TURN_USERNAME && process.env.TURN_CREDENTIAL) {
  rtcIceServers.push({
    urls: process.env.TURN_URL,
    username: process.env.TURN_USERNAME,
    credential: process.env.TURN_CREDENTIAL,
  });
}

const roomMediaDirectory = path.join(__dirname, 'uploads', 'room-media');
const postMediaDirectory = path.join(__dirname, 'uploads', 'post-media');
const allowedUploadExtensions = new Set([
  '.mp4', '.webm', '.mov',
  '.jpg', '.jpeg', '.png', '.webp', '.gif',
  '.pdf', '.doc', '.docx', '.ppt', '.pptx', '.xls', '.xlsx',
  '.csv', '.txt', '.md', '.zip', '.mp3', '.wav', '.m4a', '.aac', '.ogg',
]);
const videoExtensions = new Set(['.mp4', '.webm', '.mov']);
const imageExtensions = new Set(['.jpg', '.jpeg', '.png', '.webp', '.gif']);
const postMediaExtensions = new Set([
  '.jpg', '.jpeg', '.png', '.webp', '.gif', '.mp4', '.webm', '.mov',
]);
const maxRoomFileSize = 500 * 1024 * 1024;
const maxDocumentSize = 100 * 1024 * 1024;
const uploadRoomMedia = multer({
  storage: multer.diskStorage({
    destination(_req, _file, callback) {
      fs.mkdir(roomMediaDirectory, { recursive: true }, (err) =>
        callback(err, roomMediaDirectory)
      );
    },
    filename(_req, file, callback) {
      const extension = path.extname(file.originalname).toLowerCase().slice(0, 12);
      callback(null, `${randomUUID()}${extension}`);
    },
  }),
  limits: { fileSize: maxRoomFileSize, files: 1 },
  fileFilter(_req, file, callback) {
    const extension = path.extname(file.originalname).toLowerCase();
    if (!allowedUploadExtensions.has(extension)) {
      const error = new Error(
        'Choose a video, photo, audio clip, PDF, Office document, text file or ZIP archive'
      );
      error.statusCode = 415;
      return callback(error);
    }
    callback(null, true);
  },
}).single('file');
const uploadPostMedia = multer({
  storage: multer.diskStorage({
    destination(_req, _file, callback) {
      fs.mkdir(postMediaDirectory, { recursive: true }, (err) =>
        callback(err, postMediaDirectory)
      );
    },
    filename(_req, file, callback) {
      const extension = path.extname(file.originalname).toLowerCase().slice(0, 12);
      callback(null, `${randomUUID()}${extension}`);
    },
  }),
  limits: { fileSize: maxRoomFileSize, files: 1 },
  fileFilter(_req, file, callback) {
    if (!postMediaExtensions.has(path.extname(file.originalname).toLowerCase())) {
      const error = new Error('Choose a JPG, PNG, WebP, GIF, MP4, WebM or MOV file');
      error.statusCode = 415;
      return callback(error);
    }
    callback(null, true);
  },
}).single('file');

function parseRoomId(value) {
  const roomId = Number(value);
  return Number.isInteger(roomId) && roomId > 0 ? roomId : null;
}

function runMediaUpload(req, res) {
  return new Promise((resolve, reject) => {
    uploadRoomMedia(req, res, (error) => error ? reject(error) : resolve());
  });
}

function runPostMediaUpload(req, res) {
  return new Promise((resolve, reject) => {
    uploadPostMedia(req, res, (error) => error ? reject(error) : resolve());
  });
}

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

app.get('/rtc-config', auth, (_req, res) => {
  res.json({ iceServers: rtcIceServers });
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
         pm.media_type AS media_type,
         CASE WHEN pm.post_id IS NULL THEN p.image_url
              ELSE CONCAT('/posts/', p.post_id, '/media/file')
          END AS media_url,
         pm.original_name AS media_original_name,
         pm.file_size AS media_file_size,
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
  JOIN users u ON u.user_id = p.user_id
  LEFT JOIN post_media pm ON pm.post_id = p.post_id`;

function shapePost(row) {
  return {
    postId: row.post_id,
    content: row.content,
    imageUrl: row.image_url,
    mediaType: row.media_type,
    mediaUrl: row.media_url,
    mediaName: row.media_original_name,
    mediaSize: row.media_file_size == null ? 0 : Number(row.media_file_size),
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

// Create a feed post with an uploaded image or video attachment.
app.post('/posts/with-media', auth, async (req, res) => {
  let connection;
  let postMediaPath;
  try {
    try {
      await runPostMediaUpload(req, res);
    } catch (uploadError) {
      const status = uploadError.code === 'LIMIT_FILE_SIZE'
        ? 413
        : (uploadError.statusCode || 500);
      return res.status(status).json({
        error: status === 413
          ? 'Post media is too large (maximum 500 MB)'
          : uploadError.message,
      });
    }
    if (!req.file) return res.status(400).json({ error: 'Choose a photo or video' });

    const raw = req.body?.content;
    const content = typeof raw === 'string' ? raw.trim() : '';
    if (content.length > 1000) {
      await fs.promises.unlink(path.join(postMediaDirectory, req.file.filename))
        .catch(() => {});
      return res.status(400).json({ error: 'Post is too long (max 1000 characters)' });
    }

    const extension = path.extname(req.file.originalname).toLowerCase();
    const mediaType = videoExtensions.has(extension) ? 'video' : 'image';
    postMediaPath = req.file.filename;
    connection = await pool.getConnection();
    await connection.beginTransaction();
    const [postResult] = await connection.query(
      'INSERT INTO posts (user_id, content) VALUES (?, ?)',
      [req.userId, content]
    );
    const postId = postResult.insertId;
    await connection.query(
      `INSERT INTO post_media
        (post_id, uploader_id, media_type, storage_path, mime_type,
         original_name, file_size)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
      [
        postId,
        req.userId,
        mediaType,
        postMediaPath,
        req.file.mimetype,
        req.file.originalname.slice(0, 255),
        req.file.size,
      ]
    );
    const [rows] = await connection.query(`${POST_SELECT} WHERE p.post_id = ?`, [
      req.userId,
      postId,
    ]);
    await connection.commit();
    res.status(201).json({ post: shapePost(rows[0]) });
  } catch (err) {
    if (connection) await connection.rollback();
    if (postMediaPath) {
      await fs.promises.unlink(path.join(postMediaDirectory, postMediaPath))
        .catch(() => {});
    }
    console.error('Create post with media error:', err);
    res.status(500).json({ error: 'Could not save the post media' });
  } finally {
    if (connection) connection.release();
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

app.post('/posts/:postId/media/stream-token', auth, async (req, res) => {
  const postId = Number(req.params.postId);
  if (!Number.isInteger(postId) || postId <= 0) {
    return res.status(400).json({ error: 'Invalid post ID' });
  }
  try {
    const [rows] = await pool.query(
      `SELECT post_id FROM post_media WHERE post_id = ? LIMIT 1`,
      [postId]
    );
    if (rows.length === 0) return res.status(404).json({ error: 'Post media not found' });
    const streamToken = jwt.sign(
      { userId: req.userId, postId, postMediaStream: true },
      mediaStreamSecret,
      { expiresIn: '6h' }
    );
    res.json({ streamToken });
  } catch (err) {
    console.error('Create post media stream token error:', err);
    res.status(500).json({ error: 'Could not prepare post media for playback' });
  }
});

app.get('/posts/:postId/media/file', (req, res, next) => {
  const streamToken = req.query.streamToken;
  if (typeof streamToken !== 'string') return auth(req, res, next);
  try {
    const claims = jwt.verify(streamToken, mediaStreamSecret);
    if (claims.postMediaStream !== true ||
        Number(claims.postId) !== Number(req.params.postId)) {
      return res.status(401).json({ error: 'Invalid post media stream token' });
    }
    req.userId = claims.userId;
    next();
  } catch {
    return res.status(401).json({ error: 'Expired or invalid post media stream token' });
  }
}, async (req, res) => {
  const postId = Number(req.params.postId);
  if (!Number.isInteger(postId) || postId <= 0) {
    return res.status(400).json({ error: 'Invalid post ID' });
  }
  try {
    const [rows] = await pool.query(
      `SELECT storage_path, mime_type
         FROM post_media WHERE post_id = ? LIMIT 1`,
      [postId]
    );
    if (rows.length === 0) return res.status(404).json({ error: 'Post media not found' });
    const filePath = path.join(postMediaDirectory, path.basename(rows[0].storage_path));
    if (!fs.existsSync(filePath)) {
      return res.status(404).json({ error: 'Post media file is missing from the server' });
    }
    res.type(rows[0].mime_type);
    res.sendFile(filePath);
  } catch (err) {
    console.error('Stream post media error:', err);
    res.status(500).json({ error: 'Could not open the post media' });
  }
});

// Toggle a like/dislike for the current user. The reactions table uses
// (post_id, user_id) as its primary key, so one reaction per person is stored.
app.post('/posts/:postId/reactions', auth, async (req, res) => {
  const postId = Number(req.params.postId);
  const reactionType = req.body?.type;
  if (!Number.isInteger(postId) || postId <= 0 ||
      !['like', 'dislike'].includes(reactionType)) {
    return res.status(400).json({ error: 'Choose a valid reaction' });
  }

  let connection;
  try {
    const [posts] = await pool.query(
      'SELECT post_id FROM posts WHERE post_id = ? LIMIT 1',
      [postId]
    );
    if (posts.length === 0) return res.status(404).json({ error: 'Post not found' });

    connection = await pool.getConnection();
    await connection.beginTransaction();
    const [existing] = await connection.query(
      'SELECT type FROM reactions WHERE post_id = ? AND user_id = ? FOR UPDATE',
      [postId, req.userId]
    );

    let myReaction = reactionType;
    if (existing.length && existing[0].type === reactionType) {
      await connection.query(
        'DELETE FROM reactions WHERE post_id = ? AND user_id = ?',
        [postId, req.userId]
      );
      myReaction = null;
    } else if (existing.length) {
      await connection.query(
        'UPDATE reactions SET type = ? WHERE post_id = ? AND user_id = ?',
        [reactionType, postId, req.userId]
      );
    } else {
      await connection.query(
        'INSERT INTO reactions (post_id, user_id, type) VALUES (?, ?, ?)',
        [postId, req.userId, reactionType]
      );
    }

    const [counts] = await connection.query(
      `SELECT
         SUM(type = 'like') AS like_count,
         SUM(type = 'dislike') AS dislike_count
       FROM reactions WHERE post_id = ?`,
      [postId]
    );
    await connection.commit();
    res.json({
      postId,
      likeCount: Number(counts[0].like_count || 0),
      dislikeCount: Number(counts[0].dislike_count || 0),
      myReaction,
    });
  } catch (err) {
    if (connection) await connection.rollback();
    console.error('Post reaction error:', err);
    res.status(500).json({ error: 'Could not save your reaction' });
  } finally {
    if (connection) connection.release();
  }
});

app.get('/posts/:postId/rating', auth, async (req, res) => {
  const postId = parseRoomId(req.params.postId);
  if (!postId) return res.status(400).json({ error: 'Invalid post ID' });
  try {
    const [rows] = await pool.query(
      `SELECT ROUND(AVG(rating), 1) AS average_rating, COUNT(*) AS rating_count,
              (SELECT rating FROM post_ratings
                WHERE post_id = ? AND user_id = ?) AS my_rating
         FROM post_ratings WHERE post_id = ?`,
      [postId, req.userId, postId]
    );
    res.json({
      averageRating: Number(rows[0].average_rating || 0),
      ratingCount: Number(rows[0].rating_count || 0),
      myRating: rows[0].my_rating == null ? null : Number(rows[0].my_rating),
    });
  } catch (err) {
    if (err.code !== 'ER_NO_SUCH_TABLE') {
      console.error('Load post rating error:', err.code || err.message);
    }
    res.status(500).json({ error: 'Post rating needs backend/sql/huddle_post_rating.sql to be run once' });
  }
});

app.put('/posts/:postId/rating', auth, async (req, res) => {
  const postId = parseRoomId(req.params.postId);
  const rating = Number(req.body?.rating);
  if (!postId || !Number.isInteger(rating) || rating < 1 || rating > 5) {
    return res.status(400).json({ error: 'Choose a rating from 1 to 5 stars' });
  }
  try {
    await pool.query(
      `INSERT INTO post_ratings (post_id, user_id, rating) VALUES (?, ?, ?)
       ON DUPLICATE KEY UPDATE rating = VALUES(rating), updated_at = CURRENT_TIMESTAMP`,
      [postId, req.userId, rating]
    );
    const [rows] = await pool.query(
      `SELECT ROUND(AVG(rating), 1) AS average_rating, COUNT(*) AS rating_count
         FROM post_ratings WHERE post_id = ?`, [postId]
    );
    res.json({
      postId,
      myRating: rating,
      averageRating: Number(rows[0].average_rating || 0),
      ratingCount: Number(rows[0].rating_count || 0),
    });
  } catch (err) {
    if (err.code !== 'ER_NO_SUCH_TABLE') {
      console.error('Save post rating error:', err.code || err.message);
    }
    res.status(500).json({ error: 'Post rating needs backend/sql/huddle_post_rating.sql to be run once' });
  }
});

// Load and create comments on a feed post.
app.get('/posts/:postId/comments', auth, async (req, res) => {
  const postId = Number(req.params.postId);
  const limit = Math.min(Math.max(parseInt(req.query.limit, 10) || 100, 1), 100);
  if (!Number.isInteger(postId) || postId <= 0) {
    return res.status(400).json({ error: 'Invalid post ID' });
  }

  try {
    const [rows] = await pool.query(
      `SELECT c.comment_id, c.content, c.created_at,
              u.user_id, u.display_name, u.huddle_id
         FROM comments c
         JOIN users u ON u.user_id = c.user_id
        WHERE c.post_id = ?
        ORDER BY c.comment_id ASC LIMIT ?`,
      [postId, limit]
    );
    res.json({
      comments: rows.map((row) => ({
        commentId: row.comment_id,
        content: row.content,
        createdAt: row.created_at,
        author: {
          userId: row.user_id,
          displayName: row.display_name,
          huddleId: row.huddle_id,
        },
      })),
    });
  } catch (err) {
    console.error('Load post comments error:', err);
    res.status(500).json({ error: 'Could not load comments' });
  }
});

app.post('/posts/:postId/comments', auth, async (req, res) => {
  const postId = Number(req.params.postId);
  const content = typeof req.body?.content === 'string'
    ? req.body.content.trim()
    : '';
  if (!Number.isInteger(postId) || postId <= 0) {
    return res.status(400).json({ error: 'Invalid post ID' });
  }
  if (!content) return res.status(400).json({ error: 'Write a comment first' });
  if (content.length > 500) {
    return res.status(400).json({ error: 'Comments can be up to 500 characters' });
  }

  try {
    const [posts] = await pool.query(
      'SELECT post_id FROM posts WHERE post_id = ? LIMIT 1',
      [postId]
    );
    if (posts.length === 0) return res.status(404).json({ error: 'Post not found' });

    const [result] = await pool.query(
      'INSERT INTO comments (post_id, user_id, content) VALUES (?, ?, ?)',
      [postId, req.userId, content]
    );
    const [rows] = await pool.query(
      `SELECT c.comment_id, c.content, c.created_at,
              u.user_id, u.display_name, u.huddle_id
         FROM comments c
         JOIN users u ON u.user_id = c.user_id
        WHERE c.comment_id = ? LIMIT 1`,
      [result.insertId]
    );
    const row = rows[0];
    res.status(201).json({
      comment: {
        commentId: row.comment_id,
        content: row.content,
        createdAt: row.created_at,
        author: {
          userId: row.user_id,
          displayName: row.display_name,
          huddleId: row.huddle_id,
        },
      },
    });
  } catch (err) {
    console.error('Create post comment error:', err);
    res.status(500).json({ error: 'Could not save your comment' });
  }
});

async function removePostComment(postId, commentId, userId) {
  const [rows] = await pool.query(
    `SELECT c.user_id AS comment_author_id, p.user_id AS post_author_id
       FROM comments c JOIN posts p ON p.post_id = c.post_id
      WHERE c.comment_id = ? AND c.post_id = ? LIMIT 1`,
    [commentId, postId]
  );
  if (!rows.length) {
    const error = new Error('Comment not found');
    error.statusCode = 404;
    throw error;
  }
  if (Number(rows[0].comment_author_id) !== Number(userId) &&
      Number(rows[0].post_author_id) !== Number(userId)) {
    const error = new Error('Only the comment author or post author can delete this comment');
    error.statusCode = 403;
    throw error;
  }
  await pool.query(
    'DELETE FROM comments WHERE comment_id = ? AND post_id = ?',
    [commentId, postId]
  );
  return true;
}

app.delete('/posts/:postId/comments/:commentId', auth, async (req, res) => {
  const postId = parseRoomId(req.params.postId);
  const commentId = parseRoomId(req.params.commentId);
  if (!postId || !commentId) return res.status(400).json({ error: 'Invalid comment' });
  try {
    await removePostComment(postId, commentId, req.userId);
    res.json({ deleted: true, commentId });
  } catch (err) {
    if (err.statusCode) return res.status(err.statusCode).json({ error: err.message });
    console.error('Delete post comment error:', err);
    res.status(500).json({ error: 'Could not delete the comment' });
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

async function removeRoomMessage(roomId, messageId, userId) {
  const [rows] = await pool.query(
    `SELECT m.sender_id, rm.role
       FROM room_members rm
       LEFT JOIN room_messages m
         ON m.room_id = rm.room_id AND m.message_id = ?
      WHERE rm.room_id = ? AND rm.user_id = ? LIMIT 1`,
    [messageId, roomId, userId]
  );
  if (!rows.length) {
    const error = new Error('You are not a member of this room');
    error.statusCode = 403;
    throw error;
  }
  if (rows[0].sender_id == null) {
    const error = new Error('Message not found');
    error.statusCode = 404;
    throw error;
  }
  if (Number(rows[0].sender_id) !== Number(userId) && rows[0].role !== 'host') {
    const error = new Error('Only the sender or room host can delete this message');
    error.statusCode = 403;
    throw error;
  }
  await pool.query(
    'DELETE FROM room_messages WHERE room_id = ? AND message_id = ?',
    [roomId, messageId]
  );
  return true;
}

app.delete('/rooms/:roomId/messages/:messageId', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const messageId = parseRoomId(req.params.messageId);
  if (!roomId || !messageId) return res.status(400).json({ error: 'Invalid message' });
  try {
    await removeRoomMessage(roomId, messageId, req.userId);
    io.to(`room:${roomId}`).emit('room:message-deleted', { messageId });
    res.json({ deleted: true, messageId });
  } catch (err) {
    if (err.statusCode) return res.status(err.statusCode).json({ error: err.message });
    console.error('Delete room message error:', err);
    res.status(500).json({ error: 'Could not delete the message' });
  }
});


// Upload media to a room. Uploads are private and are served through the
// membership-checked file route below instead of public static hosting.
app.post('/rooms/:roomId/media', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  if (!roomId) return res.status(400).json({ error: 'Invalid room ID' });

  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }

    try {
      await runMediaUpload(req, res);
    } catch (uploadError) {
      const status = uploadError.code === 'LIMIT_FILE_SIZE'
        ? 413
        : (uploadError.statusCode || 500);
      return res.status(status).json({
        error: status === 413
          ? 'Video or image is too large (maximum 500 MB)'
          : uploadError.message,
      });
    }

    if (!req.file) {
      return res.status(400).json({ error: 'Choose a file to upload' });
    }

    const title = typeof req.body?.title === 'string'
      ? req.body.title.trim().slice(0, 255)
      : '';
    const extension = path.extname(req.file.originalname).toLowerCase();
    const mediaType = videoExtensions.has(extension)
      ? 'video'
      : imageExtensions.has(extension)
        ? 'image'
        : 'file';
    if (mediaType === 'file' && req.file.size > maxDocumentSize) {
      await fs.promises.unlink(path.join(roomMediaDirectory, req.file.filename))
        .catch(() => {});
      return res.status(413).json({ error: 'Room files are limited to 100 MB' });
    }
    let insertedMediaId;

    try {
      const [result] = await pool.query(
        `INSERT INTO media_uploads
          (room_id, uploader_id, media_type, source_type, media_url,
           storage_path, mime_type, original_name, title, file_size)
         VALUES (?, ?, ?, 'upload', ?, ?, ?, ?, ?, ?)`,
        [
          roomId,
          req.userId,
          mediaType,
          `/rooms/${roomId}/media/${0}/file`,
          req.file.filename,
          req.file.mimetype,
          req.file.originalname.slice(0, 255),
          title || req.file.originalname.slice(0, 255),
          req.file.size,
        ]
      );

      const mediaId = result.insertId;
      insertedMediaId = mediaId;
      const fileUrl = `/rooms/${roomId}/media/${mediaId}/file`;
      await pool.query(
        'UPDATE media_uploads SET media_url = ? WHERE media_id = ?',
        [fileUrl, mediaId]
      );

      res.status(201).json({
        media: {
          mediaId,
          roomId,
          mediaType,
          sourceType: 'upload',
          title: title || req.file.originalname.slice(0, 255),
          originalName: req.file.originalname,
          mimeType: req.file.mimetype,
          fileSize: req.file.size,
          fileUrl,
          createdAt: new Date(),
          uploader: { userId: req.userId },
        },
      });
    } catch (databaseError) {
      if (insertedMediaId) {
        await pool.query('DELETE FROM media_uploads WHERE media_id = ?', [insertedMediaId])
          .catch(() => {});
      }
      await fs.promises.unlink(path.join(roomMediaDirectory, req.file.filename))
        .catch(() => {});
      throw databaseError;
    }
  } catch (err) {
    console.error('Upload room media error:', err);
    const mediaTypeNeedsMigration = [
      'WARN_DATA_TRUNCATED',
      'ER_TRUNCATED_WRONG_VALUE_FOR_FIELD',
    ].includes(err.code);
    res.status(mediaTypeNeedsMigration ? 409 : 500).json({
      error: mediaTypeNeedsMigration
        ? "Run the media_uploads ENUM update in backend/sql/huddle_media_watch.sql"
        : 'Could not save the uploaded media',
    });
  }
});


function extractYoutubeVideoId(rawUrl) {
  let url;
  try {
    url = new URL(String(rawUrl || '').trim());
  } catch {
    return null;
  }
  if (!['http:', 'https:'].includes(url.protocol)) return null;

  const host = url.hostname.toLowerCase();
  let videoId = null;
  if (host === 'youtu.be' || host === 'www.youtu.be') {
    videoId = url.pathname.split('/').filter(Boolean)[0] || null;
  } else if ([
    'youtube.com', 'www.youtube.com', 'm.youtube.com',
    'youtube-nocookie.com', 'www.youtube-nocookie.com',
  ].includes(host)) {
    const parts = url.pathname.split('/').filter(Boolean);
    if (url.pathname === '/watch') videoId = url.searchParams.get('v');
    else if (parts.length >= 2 && ['embed', 'shorts', 'live', 'v'].includes(parts[0])) {
      videoId = parts[1];
    }
  }
  return videoId && /^[A-Za-z0-9_-]{11}$/.test(videoId) ? videoId : null;
}

// Save a YouTube link in the room gallery; no video file is copied to Huddle.
app.post('/rooms/:roomId/media/youtube', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const videoId = extractYoutubeVideoId(req.body?.url);
  const title = typeof req.body?.title === 'string'
    ? req.body.title.trim().slice(0, 255)
    : '';
  if (!roomId) return res.status(400).json({ error: 'Invalid room ID' });
  if (!videoId) return res.status(400).json({ error: 'Enter a valid YouTube video link' });

  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }

    const canonicalUrl = `https://www.youtube.com/watch?v=${videoId}`;
    const [result] = await pool.query(
      `INSERT INTO media_uploads
        (room_id, uploader_id, media_type, source_type, media_url,
         storage_path, mime_type, original_name, title, file_size, thumbnail_url)
       VALUES (?, ?, 'video', 'url', ?, NULL, 'video/youtube', ?, ?, 0, ?)`,
      [
        roomId,
        req.userId,
        canonicalUrl,
        canonicalUrl,
        title || `YouTube video ${videoId}`,
        `https://img.youtube.com/vi/${videoId}/hqdefault.jpg`,
      ]
    );
    const [users] = await pool.query(
      'SELECT display_name, huddle_id FROM users WHERE user_id = ? LIMIT 1',
      [req.userId]
    );
    const media = {
      mediaId: result.insertId,
      roomId,
      mediaType: 'video',
      sourceType: 'url',
      title: title || `YouTube video ${videoId}`,
      originalName: canonicalUrl,
      mimeType: 'video/youtube',
      fileSize: 0,
      fileUrl: canonicalUrl,
      thumbnailUrl: `https://img.youtube.com/vi/${videoId}/hqdefault.jpg`,
      createdAt: new Date().toISOString(),
      uploader: {
        userId: req.userId,
        displayName: users[0]?.display_name || 'Room member',
        huddleId: users[0]?.huddle_id || '',
      },
    };
    io.to(`room:${roomId}`).emit('media:added', { media });
    res.status(201).json({ media });
  } catch (err) {
    console.error('Add YouTube room media error:', err);
    res.status(500).json({ error: 'Could not add this YouTube video' });
  }
});

// Shared media gallery for room members.
app.get('/rooms/:roomId/media', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  if (!roomId) return res.status(400).json({ error: 'Invalid room ID' });

  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }

    const [rows] = await pool.query(
      `SELECT m.media_id, m.room_id, m.uploader_id, m.media_type,
              m.source_type, m.media_url, m.mime_type, m.original_name,
              m.title, m.file_size, m.thumbnail_url, m.created_at,
              u.display_name, u.huddle_id
         FROM media_uploads m
         JOIN users u ON u.user_id = m.uploader_id
        WHERE m.room_id = ?
        ORDER BY m.created_at DESC, m.media_id DESC
        LIMIT 200`,
      [roomId]
    );

    res.json({
      media: rows.map((row) => ({
        mediaId: row.media_id,
        roomId: row.room_id,
        mediaType: row.media_type,
        sourceType: row.source_type,
        title: row.title,
        originalName: row.original_name,
        mimeType: row.mime_type,
        fileSize: Number(row.file_size),
        fileUrl: row.media_url,
        thumbnailUrl: row.thumbnail_url,
        createdAt: row.created_at,
        uploader: {
          userId: row.uploader_id,
          displayName: row.display_name,
          huddleId: row.huddle_id,
        },
      })),
    });
  } catch (err) {
    console.error('Get room media error:', err);
    res.status(500).json({ error: 'Could not load room media' });
  }
});

// Remove a room gallery item. Its uploader or the room host may remove it.
app.delete('/rooms/:roomId/media/:mediaId', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const mediaId = parseRoomId(req.params.mediaId);
  if (!roomId || !mediaId) return res.status(400).json({ error: 'Invalid media address' });
  try {
    const [rows] = await pool.query(
      `SELECT m.uploader_id, m.storage_path, rm.role
         FROM media_uploads m
         JOIN room_members rm ON rm.room_id = m.room_id AND rm.user_id = ?
        WHERE m.media_id = ? AND m.room_id = ? LIMIT 1`,
      [req.userId, mediaId, roomId]
    );
    if (!rows.length) return res.status(404).json({ error: 'Room media not found' });
    const item = rows[0];
    if (Number(item.uploader_id) !== Number(req.userId) && item.role !== 'host') {
      return res.status(403).json({ error: 'Only the uploader or room host can remove this media' });
    }
    await pool.query('DELETE FROM media_uploads WHERE media_id = ? AND room_id = ?', [mediaId, roomId]);
    if (item.storage_path) {
      await fs.promises.unlink(path.join(roomMediaDirectory, path.basename(item.storage_path)))
        .catch((err) => { if (err.code !== 'ENOENT') console.error('Remove room media file error:', err.message); });
    }
    io.to(`room:${roomId}`).emit('media:deleted', { roomId, mediaId });
    res.json({ deleted: true, roomId, mediaId });
  } catch (err) {
    console.error('Delete room media error:', err);
    res.status(500).json({ error: 'Could not remove this room media' });
  }
});


// Issue a short-lived token scoped to one private room file. HTML video and
// image elements on Flutter Web cannot attach the Authorization header.
app.post('/rooms/:roomId/media/:mediaId/stream-token', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const mediaId = Number(req.params.mediaId);
  if (!roomId || !Number.isInteger(mediaId) || mediaId <= 0) {
    return res.status(400).json({ error: 'Invalid media address' });
  }
  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }
    const [rows] = await pool.query(
      `SELECT media_id FROM media_uploads
        WHERE media_id = ? AND room_id = ? AND source_type = 'upload'
        LIMIT 1`,
      [mediaId, roomId]
    );
    if (rows.length === 0) return res.status(404).json({ error: 'Media not found' });

    const streamToken = jwt.sign(
      { userId: req.userId, roomId, mediaId, mediaStream: true },
      mediaStreamSecret,
      { expiresIn: '6h' }
    );
    res.json({ streamToken });
  } catch (err) {
    console.error('Create media stream token error:', err);
    res.status(500).json({ error: 'Could not prepare this media for playback' });
  }
});

// Stream a private room file only to members, with HTTP range support for seek.
app.get('/rooms/:roomId/media/:mediaId/file', (req, res, next) => {
  const streamToken = req.query.streamToken;
  if (typeof streamToken !== 'string') return auth(req, res, next);
  try {
    const claims = jwt.verify(streamToken, mediaStreamSecret);
    if (claims.mediaStream !== true ||
        Number(claims.roomId) !== Number(req.params.roomId) ||
        Number(claims.mediaId) !== Number(req.params.mediaId)) {
      return res.status(401).json({ error: 'Invalid media stream token' });
    }
    req.userId = claims.userId;
    next();
  } catch {
    return res.status(401).json({ error: 'Expired or invalid media stream token' });
  }
}, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const mediaId = Number(req.params.mediaId);
  if (!roomId || !Number.isInteger(mediaId) || mediaId <= 0) {
    return res.status(400).json({ error: 'Invalid media address' });
  }

  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }

    const [rows] = await pool.query(
      `SELECT storage_path, mime_type, media_type, original_name
         FROM media_uploads
        WHERE media_id = ? AND room_id = ? AND source_type = 'upload'
        LIMIT 1`,
      [mediaId, roomId]
    );
    if (rows.length === 0 || !rows[0].storage_path) {
      return res.status(404).json({ error: 'Media file not found' });
    }

    const filePath = path.join(roomMediaDirectory, path.basename(rows[0].storage_path));
    if (!fs.existsSync(filePath)) {
      return res.status(404).json({ error: 'Media file is missing from the server' });
    }

    if (rows[0].media_type === 'file') {
      return res.download(filePath, rows[0].original_name);
    }
    res.type(rows[0].mime_type);
    res.sendFile(filePath);
  } catch (err) {
    console.error('Stream room media error:', err);
    res.status(500).json({ error: 'Could not open the media file' });
  }
});


// Create or resume the single active watch session for this room.
app.post('/rooms/:roomId/watch-sessions', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const mediaId = Number(req.body?.mediaId);
  if (!roomId || !Number.isInteger(mediaId) || mediaId <= 0) {
    return res.status(400).json({ error: 'Invalid room or media ID' });
  }

  let connection;
  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }

    connection = await pool.getConnection();
    await connection.beginTransaction();
    const [roomRows] = await connection.query(
      'SELECT room_id FROM rooms WHERE room_id = ? FOR UPDATE',
      [roomId]
    );
    if (roomRows.length === 0) {
      await connection.rollback();
      return res.status(404).json({ error: 'Room not found' });
    }

    const [mediaRows] = await connection.query(
      `SELECT media_id, title, media_type
         FROM media_uploads
        WHERE media_id = ? AND room_id = ?`,
      [mediaId, roomId]
    );
    if (mediaRows.length === 0) {
      await connection.rollback();
      return res.status(404).json({ error: 'Media not found in this room' });
    }

    const [activeRows] = await connection.query(
      `SELECT session_id, media_id, started_by, current_position_ms,
              playback_status, updated_at
         FROM watch_sessions
        WHERE room_id = ? AND session_status = 'active'
        ORDER BY session_id DESC LIMIT 1`,
      [roomId]
    );

    let session;
    if (activeRows.length && Number(activeRows[0].media_id) === mediaId) {
      session = activeRows[0];
    } else {
      await connection.query(
        `UPDATE watch_sessions SET session_status = 'ended'
          WHERE room_id = ? AND session_status = 'active'`,
        [roomId]
      );
      const [result] = await connection.query(
        `INSERT INTO watch_sessions (room_id, media_id, started_by)
         VALUES (?, ?, ?)`,
        [roomId, mediaId, req.userId]
      );
      session = {
        session_id: result.insertId,
        media_id: mediaId,
        started_by: req.userId,
        current_position_ms: 0,
        playback_status: 'paused',
        updated_at: new Date(),
      };
    }

    await connection.commit();
    res.status(201).json({
      session: {
        sessionId: session.session_id,
        roomId,
        mediaId: session.media_id,
        startedBy: session.started_by,
        currentPositionMs: Number(session.current_position_ms),
        playbackStatus: session.playback_status,
        updatedAt: session.updated_at,
        title: mediaRows[0].title,
        mediaType: mediaRows[0].media_type,
      },
    });
  } catch (err) {
    if (connection) await connection.rollback();
    console.error('Create watch session error:', err);
    res.status(500).json({ error: 'Could not start the watch session' });
  } finally {
    if (connection) connection.release();
  }
});


// Persist play, pause and seek state. The host or session starter controls it.
app.patch('/rooms/:roomId/watch-sessions/:sessionId', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const sessionId = Number(req.params.sessionId);
  const positionMs = Number(req.body?.currentPositionMs);
  const playbackStatus = req.body?.playbackStatus;
  if (!roomId || !Number.isInteger(sessionId) || sessionId <= 0 ||
      !Number.isSafeInteger(positionMs) || positionMs < 0 ||
      !['playing', 'paused'].includes(playbackStatus)) {
    return res.status(400).json({ error: 'Invalid playback state' });
  }

  try {
    const [rows] = await pool.query(
      `SELECT ws.session_id, ws.started_by, rm.role
         FROM watch_sessions ws
         JOIN room_members rm ON rm.room_id = ws.room_id AND rm.user_id = ?
        WHERE ws.session_id = ? AND ws.room_id = ?
          AND ws.session_status = 'active'
        LIMIT 1`,
      [req.userId, sessionId, roomId]
    );
    if (rows.length === 0) {
      return res.status(403).json({ error: 'Active session or room membership not found' });
    }
    await pool.query(
      `UPDATE watch_sessions
          SET current_position_ms = ?, playback_status = ?
        WHERE session_id = ? AND room_id = ?`,
      [positionMs, playbackStatus, sessionId, roomId]
    );
    res.json({
      sessionId,
      roomId,
      currentPositionMs: positionMs,
      playbackStatus,
    });
  } catch (err) {
    console.error('Update watch session error:', err);
    res.status(500).json({ error: 'Could not update playback state' });
  }
});


app.post('/rooms/:roomId/watch-sessions/:sessionId/reactions', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const sessionId = Number(req.params.sessionId);
  const reactionType = req.body?.reactionType;
  const allowedReactions = new Set(['like', 'love', 'laugh', 'wow', 'angry']);
  if (!roomId || !Number.isInteger(sessionId) || sessionId <= 0 ||
      !allowedReactions.has(reactionType)) {
    return res.status(400).json({ error: 'Invalid watch reaction' });
  }

  try {
    const [sessions] = await pool.query(
      `SELECT ws.session_id
         FROM watch_sessions ws
         JOIN room_members rm ON rm.room_id = ws.room_id AND rm.user_id = ?
        WHERE ws.session_id = ? AND ws.room_id = ?
          AND ws.session_status = 'active'
        LIMIT 1`,
      [req.userId, sessionId, roomId]
    );
    if (sessions.length === 0) {
      return res.status(403).json({ error: 'You cannot react in this room' });
    }

    const [result] = await pool.query(
      `INSERT INTO watch_reactions (session_id, user_id, reaction_type)
       VALUES (?, ?, ?)`,
      [sessionId, req.userId, reactionType]
    );
    const [users] = await pool.query(
      'SELECT display_name, huddle_id FROM users WHERE user_id = ?',
      [req.userId]
    );
    res.status(201).json({
      reaction: {
        reactionId: result.insertId,
        sessionId,
        userId: req.userId,
        displayName: users[0]?.display_name,
        huddleId: users[0]?.huddle_id,
        reactionType,
        createdAt: new Date(),
      },
    });
  } catch (err) {
    console.error('Add watch reaction error:', err);
    res.status(500).json({ error: 'Could not save the reaction' });
  }
});

// ---------------------------------------------------------------
// Room calls, shared exploration and room events
// ---------------------------------------------------------------

function roomDateToIso(value) {
  if (value instanceof Date) return value.toISOString();
  return new Date(`${String(value).replace(' ', 'T')}Z`).toISOString();
}

app.get('/rooms/:roomId/calls', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  if (!roomId) return res.status(400).json({ error: 'Invalid room ID' });
  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }
    const [rows] = await pool.query(
      `SELECT cs.call_id, cs.started_by, cs.call_status, cs.created_at,
              cs.answered_at, cs.ended_at, cs.duration_seconds,
              caller.display_name AS caller_name, caller.huddle_id AS caller_huddle_id,
              mine.call_status AS my_status,
              (SELECT COUNT(*) FROM call_participants cp
                WHERE cp.call_id = cs.call_id AND cp.joined_at IS NOT NULL) AS participant_count
         FROM call_sessions cs
         JOIN users caller ON caller.user_id = cs.started_by
         LEFT JOIN call_participants mine
           ON mine.call_id = cs.call_id AND mine.user_id = ?
        WHERE cs.room_id = ?
        ORDER BY cs.created_at DESC LIMIT 50`,
      [req.userId, roomId]
    );
    res.json({ calls: rows.map((row) => ({
      callId: row.call_id,
      callerId: row.started_by,
      callerName: row.caller_name,
      callerHuddleId: row.caller_huddle_id,
      isCaller: Number(row.started_by) === Number(req.userId),
      callStatus: row.call_status,
      myStatus: row.my_status,
      participantCount: Number(row.participant_count),
      createdAt: roomDateToIso(row.created_at),
      answeredAt: row.answered_at ? roomDateToIso(row.answered_at) : null,
      endedAt: row.ended_at ? roomDateToIso(row.ended_at) : null,
      durationSeconds: Number(row.duration_seconds),
    })) });
  } catch (err) {
    console.error('Get room call history error:', err);
    res.status(500).json({ error: 'Could not load call history. Run the room collaboration SQL first.' });
  }
});

app.get('/rooms/:roomId/events', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  if (!roomId) return res.status(400).json({ error: 'Invalid room ID' });
  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }
    const [rows] = await pool.query(
      `SELECT e.event_id, e.title, e.description,
              DATE_FORMAT(e.starts_at, '%Y-%m-%dT%H:%i:%sZ') AS starts_at_utc,
              e.created_at,
              e.created_by, u.display_name AS creator_name, u.huddle_id AS creator_huddle_id
         FROM room_events e JOIN users u ON u.user_id = e.created_by
        WHERE e.room_id = ? ORDER BY e.starts_at ASC LIMIT 100`,
      [roomId]
    );
    res.json({ events: rows.map((row) => ({
      eventId: row.event_id,
      title: row.title,
      description: row.description || '',
      startsAt: row.starts_at_utc,
      createdAt: roomDateToIso(row.created_at),
      createdBy: row.created_by,
      creatorName: row.creator_name,
      creatorHuddleId: row.creator_huddle_id,
    })) });
  } catch (err) {
    console.error('Get room events error:', err);
    res.status(500).json({ error: 'Could not load events. Run the room collaboration SQL first.' });
  }
});

app.post('/rooms/:roomId/events', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const title = typeof req.body?.title === 'string' ? req.body.title.trim() : '';
  const description = typeof req.body?.description === 'string' ? req.body.description.trim() : '';
  const startsAt = new Date(req.body?.startsAt);
  if (!roomId) return res.status(400).json({ error: 'Invalid room ID' });
  if (!title || title.length > 120 || description.length > 500 || Number.isNaN(startsAt.getTime())) {
    return res.status(400).json({ error: 'Enter a title, optional short details, and a valid date/time' });
  }
  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }
    const [result] = await pool.query(
      'INSERT INTO room_events (room_id, created_by, title, description, starts_at) VALUES (?, ?, ?, ?, ?)',
      [roomId, req.userId, title, description || null, startsAt.toISOString().slice(0, 19).replace('T', ' ')]
    );
    const [rows] = await pool.query(
      `SELECT u.display_name AS creator_name, u.huddle_id AS creator_huddle_id
         FROM users u WHERE u.user_id = ? LIMIT 1`, [req.userId]
    );
    const event = {
      eventId: result.insertId,
      title,
      description,
      startsAt: startsAt.toISOString(),
      createdAt: new Date().toISOString(),
      createdBy: req.userId,
      creatorName: rows[0]?.creator_name || 'Room member',
      creatorHuddleId: rows[0]?.creator_huddle_id || '',
    };
    io.to(`room:${roomId}`).emit('event:created', event);
    res.status(201).json({ event });
  } catch (err) {
    console.error('Create room event error:', err);
    res.status(500).json({ error: 'Could not create event. Run the room collaboration SQL first.' });
  }
});

app.get('/rooms/:roomId/exploration', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  if (!roomId) return res.status(400).json({ error: 'Invalid room ID' });
  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }
    const [rows] = await pool.query(
      `SELECT es.exploration_id, es.room_id, es.started_by, es.place_name,
              es.latitude, es.longitude, es.zoom, es.updated_at,
              u.display_name AS starter_name
         FROM room_exploration_sessions es JOIN users u ON u.user_id = es.started_by
        WHERE es.room_id = ? AND es.is_active = 1
        ORDER BY es.updated_at DESC LIMIT 1`, [roomId]
    );
    const row = rows[0];
    res.json({ session: row ? {
      explorationId: row.exploration_id,
      roomId: row.room_id,
      startedBy: row.started_by,
      starterName: row.starter_name,
      placeName: row.place_name,
      latitude: Number(row.latitude),
      longitude: Number(row.longitude),
      zoom: Number(row.zoom),
      updatedAt: roomDateToIso(row.updated_at),
    } : null });
  } catch (err) {
    console.error('Get room exploration error:', err);
    res.status(500).json({ error: 'Could not load shared map. Run the room collaboration SQL first.' });
  }
});

app.post('/rooms/:roomId/exploration', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const placeName = typeof req.body?.placeName === 'string' ? req.body.placeName.trim().slice(0, 120) : 'World tour';
  const latitude = req.body?.latitude === undefined ? 23.8103 : Number(req.body.latitude);
  const longitude = req.body?.longitude === undefined ? 90.4125 : Number(req.body.longitude);
  const zoom = req.body?.zoom === undefined ? 4 : Number(req.body.zoom);
  if (!roomId) return res.status(400).json({ error: 'Invalid room ID' });
  if (!Number.isFinite(latitude) || latitude < -85 || latitude > 85 ||
      !Number.isFinite(longitude) || longitude < -180 || longitude > 180 ||
      !Number.isFinite(zoom) || zoom < 2 || zoom > 18) {
    return res.status(400).json({ error: 'Invalid starting map location' });
  }
  try {
    if (!(await isRoomMember(roomId, req.userId))) {
      return res.status(403).json({ error: 'You are not a member of this room' });
    }
    const connection = await pool.getConnection();
    let explorationId;
    try {
      await connection.beginTransaction();
      await connection.query('UPDATE room_exploration_sessions SET is_active = 0 WHERE room_id = ? AND is_active = 1', [roomId]);
      const [result] = await connection.query(
        `INSERT INTO room_exploration_sessions
          (room_id, started_by, place_name, latitude, longitude, zoom)
         VALUES (?, ?, ?, ?, ?, ?)`,
        [roomId, req.userId, placeName || 'World tour', latitude, longitude, zoom]
      );
      explorationId = result.insertId;
      await connection.commit();
    } catch (err) {
      await connection.rollback();
      throw err;
    } finally {
      connection.release();
    }
    const [rows] = await pool.query(
      'SELECT display_name FROM users WHERE user_id = ? LIMIT 1', [req.userId]
    );
    const session = {
      explorationId,
      roomId,
      startedBy: req.userId,
      starterName: rows[0]?.display_name || 'Room member',
      placeName: placeName || 'World tour',
      latitude,
      longitude,
      zoom,
      updatedAt: new Date().toISOString(),
    };
    io.to(`room:${roomId}`).emit('explore:state', session);
    res.status(201).json({ session });
  } catch (err) {
    console.error('Start room exploration error:', err);
    res.status(500).json({ error: 'Could not start shared map. Run the room collaboration SQL first.' });
  }
});

app.put('/rooms/:roomId/exploration/:explorationId', auth, async (req, res) => {
  const roomId = parseRoomId(req.params.roomId);
  const explorationId = parseRoomId(req.params.explorationId);
  const latitude = Number(req.body?.latitude);
  const longitude = Number(req.body?.longitude);
  const zoom = Number(req.body?.zoom);
  if (!roomId || !explorationId || !Number.isFinite(latitude) || latitude < -85 || latitude > 85 ||
      !Number.isFinite(longitude) || longitude < -180 || longitude > 180 ||
      !Number.isFinite(zoom) || zoom < 2 || zoom > 18) {
    return res.status(400).json({ error: 'Invalid map location or zoom' });
  }
  try {
    const [result] = await pool.query(
      `UPDATE room_exploration_sessions es
         JOIN room_members rm ON rm.room_id = es.room_id AND rm.user_id = ?
          SET es.latitude = ?, es.longitude = ?, es.zoom = ?
        WHERE es.exploration_id = ? AND es.room_id = ? AND es.is_active = 1`,
      [req.userId, latitude, longitude, zoom, explorationId, roomId]
    );
    if (!result.affectedRows) return res.status(404).json({ error: 'Shared map session not found' });
    const state = { explorationId, roomId, latitude, longitude, zoom, updatedBy: req.userId };
    io.to(`room:${roomId}`).emit('explore:state', state);
    res.json({ state });
  } catch (err) {
    console.error('Update room exploration error:', err);
    res.status(500).json({ error: 'Could not update shared map' });
  }
});

const PORT = process.env.PORT || 3000;
const server = http.createServer(app);
server.on('error', (err) => {
  if (err.code === 'EADDRINUSE') {
    console.error(`Port ${PORT} is already in use. Stop the old Huddle backend before starting this one.`);
    process.exit(1);
  }
  console.error('Huddle backend server error:', err.message);
  process.exitCode = 1;
});
const io = new Server(server, {
  cors: { ...corsOptions, methods: ['GET', 'POST'] },
});

const graphSchema = buildSchema(`
  type Author { userId: Int!, displayName: String!, huddleId: String! }
  type Comment { commentId: Int!, content: String!, createdAt: String!, author: Author! }
  type Sender { userId: Int!, displayName: String!, huddleId: String! }
  type RoomMessage { messageId: Int!, roomId: Int!, message: String!, createdAt: String!, sender: Sender! }
  type Query {
    comments(postId: Int!): [Comment!]!
    roomMessages(roomId: Int!, limit: Int = 30, before: Int): [RoomMessage!]!
  }
  type Mutation {
    addRoomMessage(roomId: Int!, content: String!): RoomMessage!
    addComment(postId: Int!, content: String!): Comment!
    deletePost(postId: Int!): Boolean!
    deleteComment(postId: Int!, commentId: Int!): Boolean!
    deleteRoomMessage(roomId: Int!, messageId: Int!): Boolean!
  }
`);

app.post('/graphql', auth, async (req, res) => {
  const source = typeof req.body?.query === 'string' ? req.body.query : '';
  if (!source || source.length > 20000) {
    return res.status(400).json({ errors: [{ message: 'Send a GraphQL query under 20 KB' }] });
  }
  try {
    const result = await graphql({
      schema: graphSchema,
      source,
      variableValues: req.body?.variables,
      operationName: req.body?.operationName,
      contextValue: { userId: req.userId },
      rootValue: {
        comments: async ({ postId }) => {
          const [rows] = await pool.query(
            `SELECT c.comment_id, c.content, c.created_at, u.user_id,
                    u.display_name, u.huddle_id
               FROM comments c JOIN users u ON u.user_id = c.user_id
              WHERE c.post_id = ? ORDER BY c.comment_id ASC LIMIT 100`, [postId]
          );
          return rows.map((row) => ({
            commentId: row.comment_id,
            content: row.content,
            createdAt: roomDateToIso(row.created_at),
            author: { userId: row.user_id, displayName: row.display_name, huddleId: row.huddle_id },
          }));
        },
        roomMessages: async ({ roomId, limit = 30, before }, { userId }) => {
          if (!(await isRoomMember(roomId, userId))) throw new Error('You are not a member of this room');
          const safeLimit = Math.min(Math.max(Number(limit) || 30, 1), 50);
          const params = [roomId];
          let cursorSql = '';
          if (before != null) {
            cursorSql = ' AND m.message_id < ?';
            params.push(before);
          }
          params.push(safeLimit);
          const [rows] = await pool.query(
            `SELECT m.message_id, m.room_id, m.message_text, m.created_at,
                    u.user_id, u.display_name, u.huddle_id
               FROM room_messages m JOIN users u ON u.user_id = m.sender_id
              WHERE m.room_id = ?${cursorSql}
              ORDER BY m.message_id DESC LIMIT ?`, params
          );
          return rows.reverse().map((row) => ({
            messageId: row.message_id,
            roomId: row.room_id,
            message: row.message_text,
            createdAt: roomDateToIso(row.created_at),
            sender: { userId: row.user_id, displayName: row.display_name, huddleId: row.huddle_id },
          }));
        },
        addRoomMessage: async ({ roomId, content }, { userId }) => {
          const text = typeof content === 'string' ? content.trim() : '';
          if (!Number.isInteger(roomId) || roomId < 1 || !text || text.length > 5000) {
            throw new Error('Message requires a valid room and 1–5000 characters');
          }
          if (!(await isRoomMember(roomId, userId))) {
            throw new Error('You are not a member of this room');
          }
          const [result] = await pool.query(
            `INSERT INTO room_messages (room_id, sender_id, message_text)
             VALUES (?, ?, ?)`, [roomId, userId, text]
          );
          const [rows] = await pool.query(
            `SELECT m.message_id, m.room_id, m.message_text, m.created_at,
                    u.user_id, u.display_name, u.huddle_id
               FROM room_messages m JOIN users u ON u.user_id = m.sender_id
              WHERE m.message_id = ? LIMIT 1`, [result.insertId]
          );
          const row = rows[0];
          return {
            messageId: row.message_id,
            roomId: row.room_id,
            message: row.message_text,
            createdAt: roomDateToIso(row.created_at),
            sender: {
              userId: row.user_id,
              displayName: row.display_name,
              huddleId: row.huddle_id,
            },
          };
        },
        addComment: async ({ postId, content }, { userId }) => {
          const text = typeof content === 'string' ? content.trim() : '';
          if (!Number.isInteger(postId) || postId < 1 || !text || text.length > 500) {
            throw new Error('Comment requires a valid post and 1–500 characters');
          }
          const [result] = await pool.query(
            'INSERT INTO comments (post_id, user_id, content) VALUES (?, ?, ?)',
            [postId, userId, text]
          );
          const [rows] = await pool.query(
            `SELECT c.comment_id, c.content, c.created_at, u.user_id,
                    u.display_name, u.huddle_id
               FROM comments c JOIN users u ON u.user_id = c.user_id
              WHERE c.comment_id = ? LIMIT 1`, [result.insertId]
          );
          const row = rows[0];
          return {
            commentId: row.comment_id,
            content: row.content,
            createdAt: roomDateToIso(row.created_at),
            author: { userId: row.user_id, displayName: row.display_name, huddleId: row.huddle_id },
          };
        },
        deleteComment: ({ postId, commentId }, { userId }) =>
          removePostComment(postId, commentId, userId),
        deletePost: async ({ postId }, { userId }) => {
          if (!Number.isInteger(postId) || postId < 1) throw new Error('Invalid post');
          let connection;
          let storagePath;
          try {
            connection = await pool.getConnection();
            await connection.beginTransaction();
            const [posts] = await connection.query(
              `SELECT p.user_id, pm.storage_path
                 FROM posts p LEFT JOIN post_media pm ON pm.post_id = p.post_id
                WHERE p.post_id = ? FOR UPDATE`, [postId]
            );
            if (!posts.length) throw new Error('Post not found');
            if (Number(posts[0].user_id) !== Number(userId)) {
              throw new Error('Only the author can delete this post');
            }
            storagePath = posts[0].storage_path;
            await connection.query('DELETE FROM comments WHERE post_id = ?', [postId]);
            await connection.query('DELETE FROM reactions WHERE post_id = ?', [postId]);
            await connection.query('DELETE FROM post_ratings WHERE post_id = ?', [postId]);
            await connection.query('DELETE FROM post_media WHERE post_id = ?', [postId]);
            await connection.query('DELETE FROM posts WHERE post_id = ?', [postId]);
            await connection.commit();
          } catch (err) {
            if (connection) await connection.rollback();
            throw err;
          } finally {
            if (connection) connection.release();
          }
          if (storagePath) {
            await fs.promises.unlink(path.join(postMediaDirectory, path.basename(storagePath)))
              .catch((err) => { if (err.code !== 'ENOENT') console.error('Remove post media file error:', err.message); });
          }
          return true;
        },
        deleteRoomMessage: async ({ roomId, messageId }, { userId }) => {
          await removeRoomMessage(roomId, messageId, userId);
          io.to(`room:${roomId}`).emit('room:message-deleted', { messageId });
          return true;
        },
      },
    });
    res.json(result);
  } catch (err) {
    console.error('GraphQL request error:', err);
    res.status(500).json({ errors: [{ message: 'Could not process the GraphQL request' }] });
  }
});

io.use((socket, next) => {
  const token = socket.handshake.auth?.token;
  if (!token) return next(new Error('Not logged in'));
  try {
    socket.data.userId = jwt.verify(token, process.env.JWT_SECRET).userId;
    next();
  } catch {
    next(new Error('Invalid or expired token'));
  }
});

async function leaveCall(socket) {
  const roomName = socket.data.callRoom;
  const callId = socket.data.callId;
  if (!roomName) return;
  socket.to(roomName).emit('call:peer-left', { peerId: socket.id });
  socket.leave(roomName);
  socket.data.callRoom = null;
  socket.data.callId = null;

  if (!callId) return;
  try {
    await pool.query(
      `UPDATE call_participants
          SET call_status = 'left', left_at = NOW()
        WHERE call_id = ? AND user_id = ? AND call_status = 'accepted' AND joined_at IS NOT NULL`,
      [callId, socket.data.userId]
    );
    const [active] = await pool.query(
      `SELECT COUNT(*) AS count FROM call_participants
        WHERE call_id = ? AND call_status = 'accepted' AND joined_at IS NOT NULL AND left_at IS NULL`, [callId]
    );
    if (Number(active[0].count) === 0) {
      await pool.query(
        `UPDATE call_sessions
            SET call_status = IF(answered_at IS NULL, 'missed', 'completed'),
                ended_at = NOW(),
                duration_seconds = IF(answered_at IS NULL, 0, TIMESTAMPDIFF(SECOND, answered_at, NOW()))
          WHERE call_id = ? AND call_status IN ('ringing', 'active')`, [callId]
      );
      await pool.query(
        `UPDATE call_participants SET call_status = 'missed'
          WHERE call_id = ? AND call_status IN ('invited', 'accepted') AND joined_at IS NULL`, [callId]
      );
      io.to(roomName).emit('call:ended', { callId });
    }
  } catch (err) {
    console.error('Could not finish call record:', err.message);
  }
}

const scribbleWordBank = [
  'rainbow', 'telescope', 'watermelon', 'skateboard', 'butterfly',
  'popcorn', 'volcano', 'spaceship', 'cactus', 'lighthouse',
  'snowman', 'backpack', 'pancake', 'seahorse', 'jellyfish',
  'toothbrush', 'rollercoaster', 'dragon', 'guitar', 'pineapple',
];
const scribbleGames = new Map();

function getScribbleGame(roomId) {
  let game = scribbleGames.get(roomId);
  if (!game) {
    game = {
      roomId,
      phase: 'waiting',
      round: 0,
      drawerId: null,
      word: null,
      players: new Map(),
      strokes: [],
      guessed: new Set(),
      timer: null,
    };
    scribbleGames.set(roomId, game);
  }
  return game;
}

function sendScribbleState(roomId) {
  const game = scribbleGames.get(roomId);
  if (!game) return;
  const players = [...game.players.values()].map((player) => ({ ...player }));
  for (const player of players) {
    io.to(`user:${player.userId}`).emit('scribble:state', {
      roomId,
      phase: game.phase,
      round: game.round,
      drawerId: game.drawerId,
      drawerName: game.players.get(game.drawerId)?.displayName || null,
      word: player.userId === game.drawerId ? game.word : null,
      wordLength: game.word?.length || 0,
      players,
      strokes: game.strokes,
    });
  }
}

function startScribbleRound(roomId, advance = false) {
  const game = scribbleGames.get(roomId);
  if (!game) return;
  if (game.timer) clearTimeout(game.timer);
  const players = [...game.players.values()];
  if (players.length < 2) {
    game.phase = 'waiting';
    game.drawerId = null;
    game.word = null;
    game.strokes = [];
    sendScribbleState(roomId);
    return;
  }
  let drawerIndex = 0;
  if (advance && game.drawerId != null) {
    const previous = players.findIndex((player) => player.userId === game.drawerId);
    drawerIndex = previous < 0 ? 0 : (previous + 1) % players.length;
  }
  game.drawerId = players[drawerIndex].userId;
  game.word = scribbleWordBank[randomInt(scribbleWordBank.length)];
  game.round += 1;
  game.phase = 'drawing';
  game.strokes = [];
  game.guessed = new Set();
  sendScribbleState(roomId);
  game.timer = setTimeout(() => {
    io.to(`scribble:${roomId}`).emit('scribble:round-ended', { word: game.word });
    game.timer = setTimeout(() => startScribbleRound(roomId, true), 2500);
  }, 60000);
}

function leaveScribble(socket) {
  const roomId = socket.data.scribbleRoom;
  if (!roomId) return;
  socket.leave(`scribble:${roomId}`);
  socket.data.scribbleRoom = null;
  const game = scribbleGames.get(roomId);
  if (!game) return;
  game.players.delete(Number(socket.data.userId));
  if (game.drawerId === Number(socket.data.userId) && game.phase === 'drawing') {
    startScribbleRound(roomId, true);
  } else {
    sendScribbleState(roomId);
  }
  if (game.players.size === 0) {
    if (game.timer) clearTimeout(game.timer);
    scribbleGames.delete(roomId);
  }
}

io.on('connection', (socket) => {
  const userRoom = `user:${socket.data.userId}`;
  socket.join(userRoom);

  // Replay unanswered invitations when the user reconnects while the call is ringing.
  (async () => {
    try {
      const [pending] = await pool.query(
        `SELECT cs.call_id, cs.room_id, r.room_name, caller.display_name, caller.huddle_id
           FROM call_participants cp
           JOIN call_sessions cs ON cs.call_id = cp.call_id
           JOIN rooms r ON r.room_id = cs.room_id
           JOIN users caller ON caller.user_id = cs.started_by
          WHERE cp.user_id = ? AND cp.call_status = 'invited'
            AND cs.call_status IN ('ringing', 'active')
          ORDER BY cs.created_at DESC LIMIT 10`, [socket.data.userId]
      );
      for (const call of pending) {
        socket.emit('call:incoming', {
          callId: call.call_id,
          roomId: call.room_id,
          roomName: call.room_name,
          callerName: call.display_name,
          callerHuddleId: call.huddle_id,
        });
      }
    } catch (err) {
      // The collaboration migration may not be installed yet.
      if (err.code !== 'ER_NO_SUCH_TABLE') console.error('Could not replay calls:', err.message);
    }
  })();

  socket.on('room:subscribe', async (payload = {}, acknowledge) => {
    const roomId = parseRoomId(payload.roomId);
    if (!roomId || !(await isRoomMember(roomId, socket.data.userId))) {
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'You are not a member of this room' });
      return;
    }
    socket.join(`room:${roomId}`);
    if (typeof acknowledge === 'function') acknowledge({ ok: true });
  });

  socket.on('scribble:join', async (payload = {}, acknowledge) => {
    const roomId = parseRoomId(payload.roomId);
    if (!roomId || !(await isRoomMember(roomId, socket.data.userId))) {
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'You are not a member of this room' });
      return;
    }
    if (socket.data.scribbleRoom) leaveScribble(socket);
    try {
      const [users] = await pool.query(
        'SELECT user_id, display_name FROM users WHERE user_id = ? LIMIT 1',
        [socket.data.userId]
      );
      if (!users.length) {
        if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Your account was not found' });
        return;
      }
      const game = getScribbleGame(roomId);
      const previous = game.players.get(Number(socket.data.userId));
      game.players.set(Number(socket.data.userId), {
        userId: Number(socket.data.userId),
        displayName: users[0].display_name,
        score: previous?.score || 0,
      });
      socket.data.scribbleRoom = roomId;
      socket.join(`scribble:${roomId}`);
      sendScribbleState(roomId);
      if (typeof acknowledge === 'function') acknowledge({ ok: true });
    } catch (err) {
      console.error('Could not join Scribble game:', err.message);
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Could not join the game' });
    }
  });

  socket.on('scribble:start', (payload = {}, acknowledge) => {
    const roomId = parseRoomId(payload.roomId);
    const game = roomId && scribbleGames.get(roomId);
    if (!game || socket.data.scribbleRoom !== roomId || !game.players.has(Number(socket.data.userId))) {
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Join the room game first' });
      return;
    }
    if (game.players.size < 2) {
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Invite at least one more room member to start' });
      return;
    }
    if (game.phase === 'waiting') startScribbleRound(roomId);
    if (typeof acknowledge === 'function') acknowledge({ ok: true });
  });

  socket.on('scribble:stroke', (payload = {}) => {
    const roomId = parseRoomId(payload.roomId);
    const game = roomId && scribbleGames.get(roomId);
    const strokeId = typeof payload.strokeId === 'string' ? payload.strokeId.slice(0, 80) : '';
    const color = typeof payload.color === 'string' && /^#[0-9a-fA-F]{6}$/.test(payload.color)
      ? payload.color
      : '#2D1A45';
    const width = Math.min(Math.max(Number(payload.width) || 4, 1), 18);
    const rawPoints = Array.isArray(payload.points) ? payload.points.slice(0, 200) : [];
    if (!game || socket.data.scribbleRoom !== roomId || game.phase !== 'drawing' ||
        game.drawerId !== Number(socket.data.userId) || !strokeId || rawPoints.length === 0) return;
    const points = rawPoints.filter((point) => point &&
      Number.isFinite(Number(point.x)) && Number(point.x) >= 0 && Number(point.x) <= 1 &&
      Number.isFinite(Number(point.y)) && Number(point.y) >= 0 && Number(point.y) <= 1)
      .map((point) => ({ x: Number(point.x), y: Number(point.y) }));
    if (points.length === 0) return;
    const stroke = { strokeId, color, width, points };
    const index = game.strokes.findIndex((item) => item.strokeId === strokeId);
    if (index < 0) game.strokes.push(stroke);
    else game.strokes[index] = stroke;
    if (game.strokes.length > 500) game.strokes.shift();
    socket.to(`scribble:${roomId}`).emit('scribble:stroke', stroke);
  });

  socket.on('scribble:clear', (payload = {}) => {
    const roomId = parseRoomId(payload.roomId);
    const game = roomId && scribbleGames.get(roomId);
    if (!game || socket.data.scribbleRoom !== roomId || game.drawerId !== Number(socket.data.userId)) return;
    game.strokes = [];
    io.to(`scribble:${roomId}`).emit('scribble:clear', {});
  });

  socket.on('scribble:guess', (payload = {}, acknowledge) => {
    const roomId = parseRoomId(payload.roomId);
    const game = roomId && scribbleGames.get(roomId);
    const player = game?.players.get(Number(socket.data.userId));
    const guess = typeof payload.guess === 'string' ? payload.guess.trim().slice(0, 80) : '';
    if (!game || socket.data.scribbleRoom !== roomId || game.phase !== 'drawing' ||
        !player || game.drawerId === player.userId || !guess) {
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'You cannot guess right now' });
      return;
    }
    const correct = guess.toLocaleLowerCase() === String(game.word).toLocaleLowerCase();
    if (correct && !game.guessed.has(player.userId)) {
      game.guessed.add(player.userId);
      player.score += 10;
    }
    io.to(`scribble:${roomId}`).emit('scribble:guess', {
      displayName: player.displayName,
      guess: correct ? null : guess,
      correct,
    });
    if (correct) sendScribbleState(roomId);
    if (typeof acknowledge === 'function') acknowledge({ ok: true, correct });

    const guessers = game.players.size - 1;
    if (correct && game.guessed.size >= guessers) {
      if (game.timer) clearTimeout(game.timer);
      io.to(`scribble:${roomId}`).emit('scribble:round-ended', { word: game.word });
      game.timer = setTimeout(() => startScribbleRound(roomId, true), 2500);
    }
  });

  socket.on('scribble:leave', () => leaveScribble(socket));

  socket.on('call:invite', async (payload = {}, acknowledge) => {
    const roomId = parseRoomId(payload.roomId);
    if (!roomId || !(await isRoomMember(roomId, socket.data.userId))) {
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'You are not a member of this room' });
      return;
    }
    try {
      const [roomRows] = await pool.query('SELECT room_name FROM rooms WHERE room_id = ? LIMIT 1', [roomId]);
      const [memberRows] = await pool.query(
        `SELECT u.user_id FROM room_members rm JOIN users u ON u.user_id = rm.user_id
          WHERE rm.room_id = ?`, [roomId]
      );
      const [activeCalls] = await pool.query(
        `SELECT call_id FROM call_sessions WHERE room_id = ?
          AND call_status IN ('ringing', 'active')
          ORDER BY created_at DESC LIMIT 1`, [roomId]
      );
      let callId;
      if (activeCalls.length) {
        callId = activeCalls[0].call_id;
      } else {
        const [created] = await pool.query(
          'INSERT INTO call_sessions (room_id, started_by) VALUES (?, ?)', [roomId, socket.data.userId]
        );
        callId = created.insertId;
      }
      const [existingParticipants] = await pool.query(
        'SELECT user_id, call_status FROM call_participants WHERE call_id = ?', [callId]
      );
      const existingIds = new Set(existingParticipants.map((row) => Number(row.user_id)));
      const newParticipants = memberRows
        .filter((member) => !existingIds.has(Number(member.user_id)))
        .map((member) => [callId, member.user_id]);
      if (newParticipants.length) {
        await pool.query(
          `INSERT INTO call_participants (call_id, user_id) VALUES ${newParticipants.map(() => '(?, ?)').join(', ')}`,
          newParticipants.flat()
        );
      }
      const retryInviteIds = memberRows
        .filter((member) => Number(member.user_id) !== Number(socket.data.userId))
        .map((member) => Number(member.user_id));
      if (retryInviteIds.length) {
        await pool.query(
          `UPDATE call_participants
              SET call_status = 'invited', joined_at = NULL, left_at = NULL
            WHERE call_id = ? AND user_id IN (${retryInviteIds.map(() => '?').join(', ')})
              AND (call_status IN ('left', 'declined', 'missed')
                   OR (call_status = 'accepted' AND joined_at IS NULL))`,
          [callId, ...retryInviteIds]
        );
      }
      const callerState = existingParticipants.find(
        (row) => Number(row.user_id) === Number(socket.data.userId)
      );
      if (callerState?.call_status === 'left') {
        await pool.query(
          `UPDATE call_participants SET call_status = 'accepted',
                  accepted_at = COALESCE(accepted_at, NOW()), joined_at = NULL, left_at = NULL
            WHERE call_id = ? AND user_id = ?`, [callId, socket.data.userId]
        );
      }
      const [participantStates] = await pool.query(
        'SELECT user_id, call_status FROM call_participants WHERE call_id = ?', [callId]
      );
      const statusByUser = new Map(participantStates.map((row) => [Number(row.user_id), row.call_status]));
      const [callerRows] = await pool.query(
        'SELECT display_name, huddle_id FROM users WHERE user_id = ? LIMIT 1', [socket.data.userId]
      );
      let inviteeCount = 0;
      for (const member of memberRows) {
        if (Number(member.user_id) === Number(socket.data.userId)) continue;
        if (statusByUser.get(Number(member.user_id)) !== 'invited') continue;
        io.to(`user:${member.user_id}`).emit('call:incoming', {
          callId,
          roomId,
          roomName: roomRows[0]?.room_name || 'Huddle room',
          callerName: callerRows[0]?.display_name || 'Room member',
          callerHuddleId: callerRows[0]?.huddle_id || '',
        });
        inviteeCount += 1;
      }
      if (typeof acknowledge === 'function') acknowledge({
        ok: true,
        callId,
        inviteeCount,
      });
    } catch (err) {
      console.error('Create call invite error:', err);
      if (typeof acknowledge === 'function') acknowledge({
        ok: false,
        error: err.code === 'ER_NO_SUCH_TABLE'
          ? 'Run backend/sql/huddle_rooms_collaboration.sql in MySQL Workbench first'
          : 'Could not create the call invitation',
      });
    }
  });

  socket.on('call:respond', async (payload = {}, acknowledge) => {
    const callId = parseRoomId(payload.callId);
    const accept = payload.accept === true;
    if (!callId) {
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Invalid call' });
      return;
    }
    try {
      const [rows] = await pool.query(
        `SELECT cs.room_id, cs.started_by, cp.call_status
           FROM call_sessions cs JOIN call_participants cp ON cp.call_id = cs.call_id
          WHERE cs.call_id = ? AND cp.user_id = ? AND cs.call_status IN ('ringing', 'active') LIMIT 1`,
        [callId, socket.data.userId]
      );
      if (!rows.length) {
        if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'This call is no longer available' });
        return;
      }
      if (accept) {
        await pool.query(
          `UPDATE call_participants SET call_status = 'accepted', accepted_at = COALESCE(accepted_at, NOW())
            WHERE call_id = ? AND user_id = ? AND call_status = 'invited'`,
          [callId, socket.data.userId]
        );
        io.to(`user:${rows[0].started_by}`).emit('call:invite-response', {
          callId, userId: socket.data.userId, status: 'accepted',
        });
      } else {
        await pool.query(
          `UPDATE call_participants SET call_status = 'declined', left_at = NOW()
            WHERE call_id = ? AND user_id = ? AND call_status = 'invited'`,
          [callId, socket.data.userId]
        );
        io.to(`user:${rows[0].started_by}`).emit('call:invite-response', {
          callId, userId: socket.data.userId, status: 'declined',
        });
      }
      if (typeof acknowledge === 'function') acknowledge({ ok: true, roomId: rows[0].room_id });
    } catch (err) {
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Could not update the call' });
    }
  });

  socket.on('call:cancel', async (payload = {}) => {
    const callId = parseRoomId(payload.callId);
    if (!callId) return;
    try {
      const [calls] = await pool.query(
        `SELECT room_id FROM call_sessions
          WHERE call_id = ? AND started_by = ? AND answered_at IS NULL
            AND call_status = 'ringing' LIMIT 1`, [callId, socket.data.userId]
      );
      if (!calls.length) return;
      await pool.query(
        `UPDATE call_sessions SET call_status = 'cancelled', ended_at = NOW()
          WHERE call_id = ? AND answered_at IS NULL AND call_status = 'ringing'`, [callId]
      );
      await pool.query(
        `UPDATE call_participants SET call_status = IF(user_id = ?, 'left', 'missed')
          WHERE call_id = ? AND call_status IN ('invited', 'accepted') AND joined_at IS NULL`,
        [socket.data.userId, callId]
      );
      io.to(`room:${calls[0].room_id}`).emit('call:ended', { callId, status: 'cancelled' });
    } catch (err) {
      console.error('Cancel call error:', err.message);
    }
  });

  socket.on('watch:join', async (payload = {}, acknowledge) => {
    const roomId = parseRoomId(payload.roomId);
    if (!roomId || !(await isRoomMember(roomId, socket.data.userId))) {
      if (typeof acknowledge === 'function') {
        acknowledge({ ok: false, error: 'You are not a member of this room' });
      }
      return;
    }
    if (socket.data.watchRoom) socket.leave(`watch:${socket.data.watchRoom}`);
    socket.data.watchRoom = roomId;
    socket.join(`watch:${roomId}`);
    const [sessions] = await pool.query(
      `SELECT session_id, current_position_ms, playback_status
         FROM watch_sessions
        WHERE room_id = ? AND session_status = 'active'
        ORDER BY session_id DESC LIMIT 1`, [roomId]
    );
    const active = sessions[0];
    if (typeof acknowledge === 'function') acknowledge({
      ok: true,
      state: active ? {
        sessionId: active.session_id,
        currentPositionMs: Number(active.current_position_ms),
        playbackStatus: active.playback_status,
      } : null,
    });
  });

  socket.on('watch:state', async (payload = {}) => {
    const roomId = parseRoomId(payload.roomId);
    const sessionId = Number(payload.sessionId);
    const positionMs = Number(payload.currentPositionMs);
    if (!roomId || socket.data.watchRoom !== roomId ||
        !Number.isInteger(sessionId) || sessionId <= 0 ||
        !Number.isSafeInteger(positionMs) || positionMs < 0 ||
        !['playing', 'paused'].includes(payload.playbackStatus)) return;

    const [sessions] = await pool.query(
      `SELECT ws.started_by, rm.role
         FROM watch_sessions ws
         JOIN room_members rm ON rm.room_id = ws.room_id AND rm.user_id = ?
        WHERE ws.session_id = ? AND ws.room_id = ?
          AND ws.session_status = 'active'
        LIMIT 1`,
      [socket.data.userId, sessionId, roomId]
    );
    if (sessions.length === 0) return;

    socket.to(`watch:${roomId}`).emit('watch:state', {
      sessionId,
      currentPositionMs: positionMs,
      playbackStatus: payload.playbackStatus,
      updatedBy: socket.data.userId,
    });
  });

  socket.on('watch:open', async (payload = {}, acknowledge) => {
    const roomId = parseRoomId(payload.roomId);
    const mediaId = parseRoomId(payload.mediaId);
    if (!roomId || !mediaId || socket.data.callRoom !== `call:${roomId}`) {
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Join the room call first' });
      return;
    }
    try {
      const [rows] = await pool.query(
        `SELECT media_id FROM media_uploads
          WHERE media_id = ? AND room_id = ? LIMIT 1`, [mediaId, roomId]
      );
      if (!rows.length) {
        if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Room media not found' });
        return;
      }
      socket.to(socket.data.callRoom).emit('watch:open', { roomId, mediaId });
      if (typeof acknowledge === 'function') acknowledge({ ok: true });
    } catch (err) {
      console.error('Broadcast room watch open error:', err);
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Could not open this video for call members' });
    }
  });

  socket.on('watch:reaction', (payload = {}) => {
    const roomId = parseRoomId(payload.roomId);
    const allowed = ['like', 'love', 'laugh', 'wow', 'angry'];
    if (!roomId || socket.data.watchRoom !== roomId ||
        !allowed.includes(payload.reactionType)) return;
    socket.to(`watch:${roomId}`).emit('watch:reaction', {
      reactionType: payload.reactionType,
      userId: socket.data.userId,
    });
  });

  socket.on('watch:close', async (payload = {}) => {
    const roomId = parseRoomId(payload.roomId);
    const sessionId = parseRoomId(payload.sessionId);
    if (!roomId || !sessionId || socket.data.watchRoom !== roomId) return;
    try {
      const [sessions] = await pool.query(
        `SELECT session_id FROM watch_sessions ws
          JOIN room_members rm ON rm.room_id = ws.room_id AND rm.user_id = ?
         WHERE ws.session_id = ? AND ws.room_id = ? AND ws.session_status = 'active'
         LIMIT 1`,
        [socket.data.userId, sessionId, roomId]
      );
      if (!sessions.length) return;
      await pool.query(
        `UPDATE watch_sessions SET session_status = 'ended'
          WHERE session_id = ? AND room_id = ? AND session_status = 'active'`,
        [sessionId, roomId]
      );
      socket.to(`watch:${roomId}`).emit('watch:close', { roomId, sessionId });
    } catch (err) {
      console.error('Close shared playback error:', err.message);
    }
  });

  socket.on('call:join', async (payload = {}, acknowledge) => {
    const roomId = parseRoomId(payload.roomId);
    if (!roomId || !(await isRoomMember(roomId, socket.data.userId))) {
      socket.emit('call:error', { error: 'You are not a member of this room' });
      if (typeof acknowledge === 'function') {
        acknowledge({ ok: false, error: 'You are not a member of this room' });
      }
      return;
    }

    const callId = parseRoomId(payload.callId);
    if (!callId) {
      socket.emit('call:error', { error: 'Call invitation is missing. Start a new call from the room.' });
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'Invalid call invitation' });
      return;
    }
    const [callRows] = await pool.query(
      `SELECT cs.call_status, cp.call_status AS participant_status
         FROM call_sessions cs JOIN call_participants cp ON cp.call_id = cs.call_id
        WHERE cs.call_id = ? AND cs.room_id = ? AND cp.user_id = ? LIMIT 1`,
      [callId, roomId, socket.data.userId]
    );
    if (!callRows.length || !['ringing', 'active'].includes(callRows[0].call_status) ||
        !['invited', 'accepted'].includes(callRows[0].participant_status)) {
      socket.emit('call:error', { error: 'This call invitation has expired' });
      if (typeof acknowledge === 'function') acknowledge({ ok: false, error: 'This call invitation has expired' });
      return;
    }

    if (socket.data.callRoom) {
      await leaveCall(socket);
    }

    const [users] = await pool.query(
      'SELECT user_id, display_name, huddle_id FROM users WHERE user_id = ? LIMIT 1',
      [socket.data.userId]
    );
    const user = users[0];
    const roomName = `call:${roomId}`;
    const existingIds = [...(io.sockets.adapter.rooms.get(roomName) || [])]
      .filter((id) => id !== socket.id);
    const peers = existingIds.map((id) => {
      const peerSocket = io.sockets.sockets.get(id);
      return {
        peerId: id,
        user: peerSocket?.data.user || { displayName: 'Room member' },
      };
    });

    socket.data.user = {
      userId: user.user_id,
      displayName: user.display_name,
      huddleId: user.huddle_id,
    };
    socket.data.callRoom = roomName;
    socket.data.callId = callId;
    socket.join(roomName);
    await pool.query(
      `UPDATE call_participants SET call_status = 'accepted',
              accepted_at = COALESCE(accepted_at, NOW()), joined_at = NOW(), left_at = NULL
        WHERE call_id = ? AND user_id = ?`, [callId, socket.data.userId]
    );
    const [acceptedRows] = await pool.query(
      `SELECT COUNT(*) AS count FROM call_participants
        WHERE call_id = ? AND call_status = 'accepted' AND joined_at IS NOT NULL AND left_at IS NULL`, [callId]
    );
    if (Number(acceptedRows[0].count) >= 2) {
      await pool.query(
        `UPDATE call_sessions SET call_status = 'active', answered_at = COALESCE(answered_at, NOW())
          WHERE call_id = ? AND call_status IN ('ringing', 'active')`, [callId]
      );
    }
    socket.to(roomName).emit('call:peer-joined', {
      peerId: socket.id,
      user: socket.data.user,
    });
    io.to(`room:${roomId}`).emit('call:status', { callId, status: 'active', participantCount: Number(acceptedRows[0].count) });
    socket.emit('call:joined', { ok: true, selfId: socket.id, peers });
    if (typeof acknowledge === 'function') {
      acknowledge({ ok: true, selfId: socket.id, peers });
    }
  });

  socket.on('call:signal', (payload = {}) => {
    const targetId = payload.targetId;
    if (typeof targetId !== 'string' || !socket.data.callRoom ||
        !io.sockets.adapter.rooms.get(socket.data.callRoom)?.has(targetId)) return;
    io.to(targetId).emit('call:signal', {
      fromId: socket.id,
      signal: payload.signal,
    });
  });

  socket.on('call:screen-state', (payload = {}) => {
    if (!socket.data.callRoom) return;
    const streamId = typeof payload.streamId === 'string' && payload.streamId.length <= 200
      ? payload.streamId
      : null;
    socket.to(socket.data.callRoom).emit('call:screen-state', {
      peerId: socket.id,
      streamId,
    });
  });

  socket.on('call:reaction', (payload = {}) => {
    if (!socket.data.callRoom) return;
    const allowed = new Set(['❤️', '😂', '👏', '😮']);
    if (typeof payload.reaction !== 'string' || !allowed.has(payload.reaction)) return;
    socket.to(socket.data.callRoom).emit('call:reaction', {
      peerId: socket.id,
      reaction: payload.reaction,
    });
  });

  socket.on('call:leave', () => {
    leaveCall(socket);
  });

  socket.on('disconnect', () => {
    leaveCall(socket);
    leaveScribble(socket);
  });
});

// 0.0.0.0 = accept connections from other devices on the Wi-Fi (your phone)
server.listen(PORT, '0.0.0.0', () => {
  console.log(`Huddle backend ${backendBuild} running on port ${PORT}`);
});
