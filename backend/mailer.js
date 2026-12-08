const nodemailer = require('nodemailer');
require('dotenv').config();

// MAIL_DEV_CONSOLE=true  -> no real email, the code is printed in this terminal
// MAIL_DEV_CONSOLE=false -> real email through Gmail (needs MAIL_USER + MAIL_APP_PASSWORD)
const devConsole = process.env.MAIL_DEV_CONSOLE === 'true';
const mailUser = (process.env.MAIL_USER || '').trim();
// Google displays App Passwords with visual spaces; SMTP expects the 16
// characters only. Normalize copied Render/local values before authenticating.
const mailAppPassword = (process.env.MAIL_APP_PASSWORD || '').replace(/\s+/g, '');
const resendApiKey = (process.env.RESEND_API_KEY || '').trim();
const resendFrom = (process.env.RESEND_FROM || 'onboarding@resend.dev').trim();

const transporter = devConsole || resendApiKey
  ? null
  : nodemailer.createTransport({
      service: 'gmail',
      connectionTimeout: 8_000,
      greetingTimeout: 8_000,
      socketTimeout: 10_000,
      auth: {
        user: mailUser,
        pass: mailAppPassword,
      },
    });

async function sendVerificationCode(to, code) {
  if (devConsole) {
    console.log(`[DEV MAIL] Verification code for ${to}: ${code}`);
    return;
  }

  // Render's Free web services block outbound SMTP. Resend's REST API uses
  // HTTPS (port 443), so it works there without a paid Render instance.
  if (resendApiKey) {
    const response = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${resendApiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        from: resendFrom,
        to: [to],
        subject: 'Your Huddle verification code',
        text:
          `Your Huddle verification code is ${code}.\n` +
          'It expires in 10 minutes. If you did not request it, ignore this email.',
        html: `
          <div style="font-family:Arial,sans-serif;max-width:420px;margin:auto">
            <h2 style="color:#63349B">Huddle</h2>
            <p>Your verification code is:</p>
            <p style="font-size:34px;font-weight:bold;letter-spacing:8px;margin:16px 0">${code}</p>
            <p style="color:#666">It expires in 10 minutes.
            If you did not request this, you can ignore this email.</p>
          </div>`,
      }),
      signal: AbortSignal.timeout(15_000),
    });
    const result = await response.json().catch(() => ({}));
    if (!response.ok) {
      throw new Error(`Resend API ${response.status}: ${result.message || 'email request failed'}`);
    }
    return;
  }

  await transporter.sendMail({
    from: `"Huddle" <${mailUser}>`,
    to,
    subject: 'Your Huddle verification code',
    text:
      `Your Huddle verification code is ${code}.\n` +
      `It expires in 10 minutes. If you did not request it, ignore this email.`,
    html: `
      <div style="font-family:Arial,sans-serif;max-width:420px;margin:auto">
        <h2 style="color:#63349B">Huddle</h2>
        <p>Your verification code is:</p>
        <p style="font-size:34px;font-weight:bold;letter-spacing:8px;margin:16px 0">${code}</p>
        <p style="color:#666">It expires in 10 minutes.
        If you did not request this, you can ignore this email.</p>
      </div>`,
  });
}

module.exports = { sendVerificationCode };
