import nodemailer, { type Transporter } from 'nodemailer';
import { config } from './config.js';

export interface Mail { to: string; subject: string; text: string }

/** Testlar yuborilgan xatlarni shu yerdan o'qiydi. */
export const testOutbox: Mail[] = [];

export class MailUnavailableError extends Error {}

let transport: Transporter | null = null;

/** Xat yuborish mumkinmi — so'rov boshida, hisob qidirilishidan OLDIN tekshiriladi (enumeratsiya yo'q). */
export function mailConfigured(): boolean {
  return config.env === 'test' || Boolean(config.mail.smtpUrl) || (config.demoMode && config.env !== 'production');
}

const SEND_TIMEOUT_MS = 20_000;

/**
 * SMTP (`SMTP_URL`) bo'lsa xat yuboriladi. Test — xotiraga; demo rejimi — konsolga
 * (faqat productiondan tashqarida). Aks holda xat yuborilmaydi: maxfiy kod logga tushmaydi.
 */
export async function sendMail(m: Mail): Promise<void> {
  if (config.env === 'test') { testOutbox.push(m); return; }
  if (config.mail.smtpUrl) {
    transport ??= nodemailer.createTransport(config.mail.smtpUrl);
    let timer: NodeJS.Timeout | undefined;
    await Promise.race([
      transport.sendMail({ from: config.mail.from, ...m }),
      new Promise((_, reject) => { timer = setTimeout(() => reject(new Error('SMTP timeout')), SEND_TIMEOUT_MS); }),
    ]).finally(() => clearTimeout(timer));
    return;
  }
  if (config.demoMode && config.env !== 'production') {
    console.info(`[demo mail] to=${m.to} subject=${m.subject}\n${m.text}`);
    return;
  }
  throw new MailUnavailableError('E-pochta yuborish sozlanmagan (SMTP_URL)');
}
