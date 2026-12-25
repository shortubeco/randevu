// MariaDB / MySQL hata kodları (mysql2 "code" alanı)
export const UNIQUE_VIOLATION = 'ER_DUP_ENTRY';
export const FOREIGN_KEY_VIOLATION = 'ER_NO_REFERENCED_ROW_2';

export function dbCode(err: unknown): string | undefined {
  return (err as { code?: string }).code;
}
