export class DomainError extends Error {
  constructor(
    readonly code: string,
    message: string,
    readonly status = 400,
    readonly detail: unknown = undefined,
  ) {
    super(message);
    this.name = 'DomainError';
  }
}

export const err = {
  stalePlan: (base: string, current: string) =>
    new DomainError('stale_plan_version', 'Taklif eskirgan reja versiyasiga asoslangan', 409, { base, current }),
  notFound: (what: string) => new DomainError('not_found', `${what} topilmadi`, 404),
  locked: (key: string) =>
    new DomainError('action_locked', `"${key}" foydalanuvchi tomonidan qulflangan; AI uni o'zgartira olmaydi`, 409, { stableKey: key }),
  invalid: (msg: string, detail?: unknown) => new DomainError('invalid_input', msg, 400, detail),
  forbidden: (msg: string) => new DomainError('forbidden', msg, 403),
  conflict: (msg: string, detail?: unknown) => new DomainError('conflict', msg, 409, detail),
};
