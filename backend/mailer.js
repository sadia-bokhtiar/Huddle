const nodemailer = require('nodemailer');
require('dotenv').config();

// MAIL_DEV_CONSOLE=true  -> no real email, the code is printed in this terminal
// MAIL_DEV_CONSOLE=false -> real email through Gmail (needs MAIL_USER + MAIL_APP_PASSWORD)
const devConsole = process.env.MAIL_DEV_CONSOLE === 'true';

const transporter = devConsole
  ? null
  : nodemailer.createTransport({
      service: 'gmail',
      auth: {
        user: process.env.MAIL_USER,
        pass: process.env.MAIL_APP_PASSWORD,
      },
    });

async function sendVerificationCode(to, code) {
  if (devConsole) {
    console.log(`[DEV MAIL] Verification code for ${to}: ${code}`);
    return;
  }

  await transporter.sendMail({
    from: `"Huddle" <${process.env.MAIL_USER}>`,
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