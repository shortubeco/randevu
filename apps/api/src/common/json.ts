// MariaDB'de JSON kolonu metin olarak döner; nesneye çevirir.
export function fromJson<T>(value: unknown): T | null {
  if (value === null || value === undefined) return null;
  return typeof value === 'string' ? (JSON.parse(value) as T) : (value as T);
}
