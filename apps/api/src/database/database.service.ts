import { Injectable, Logger, OnModuleDestroy } from '@nestjs/common';
import { createPool, Pool, PoolConnection, ResultSetHeader } from 'mysql2/promise';

export interface QueryResult<T> {
  rows: T[];
  // SELECT ve RETURNING için satır sayısı, diğer komutlarda etkilenen satır sayısı.
  rowCount: number;
}

export interface DbClient {
  query<T = any>(text: string, params?: unknown[]): Promise<QueryResult<T>>;
}

type Runner = Pick<Pool, 'query'>;

// Her yeni bağlantıda bir kez çalışır:
// - ANSI_QUOTES: tablo ve kolon adları çift tırnakla yazılır ("User"); metinler tek tırnaklıdır.
// - time_zone: DATETIME kolonları UTC tutar, now() da UTC döner.
const SESSION_SQL = `SET SESSION
  sql_mode = 'STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION,ANSI_QUOTES',
  time_zone = '+00:00',
  transaction_isolation = 'READ-COMMITTED'`;

// Sorgularda $1, $2 ... yazılır; aynı numara birden fazla kez kullanılabilir.
// Dizi parametresi yalnızca "IN ($1)" içinde kullanılır; boş dizi hiçbir satırla eşleşmez.
export function bind(text: string, params: unknown[]): { sql: string; values: unknown[] } {
  const values: unknown[] = [];
  const sql = text.replace(/\$(\d+)/g, (_, n: string) => {
    const index = Number(n) - 1;
    if (index >= params.length) throw new Error(`Sorguda $${n} var, parametre verilmemiş`);
    const value = params[index];
    values.push(Array.isArray(value) && value.length === 0 ? null : value);
    return '?';
  });
  return { sql, values };
}

async function run<T>(runner: Runner, text: string, params: unknown[] = []): Promise<QueryResult<T>> {
  const { sql, values } = bind(text, params);
  const [result] = await runner.query(sql, values);
  if (Array.isArray(result)) return { rows: result as T[], rowCount: result.length };
  return { rows: [], rowCount: (result as ResultSetHeader).affectedRows };
}

@Injectable()
export class DatabaseService implements OnModuleDestroy, DbClient {
  private readonly logger = new Logger('Database');
  private readonly pool: Pool;

  constructor() {
    // DATABASE_URL, cPanel'de tanımlanan ortam değişkeninden okunur.
    this.pool = createPool({
      uri: process.env.DATABASE_URL,
      connectionLimit: 5,
      // Boşta kalan bağlantılar kapatılır: paylaşımlı sunucuda bağlantı sayısı ve süresi sınırlıdır.
      maxIdle: 0,
      idleTimeout: 30_000,
      charset: 'utf8mb4_turkish_ci',
      timezone: 'Z',
      dateStrings: ['DATE'], // 2026-11-06 gibi; saat dilimi kaymasın
      decimalNumbers: true,
      stringifyObjects: true,
      // BOOLEAN, MariaDB'de TINYINT(1)'dir; API true/false döner.
      typeCast: (field, next) => {
        if (field.type === 'TINY' && field.length === 1) {
          const v = field.string();
          return v === null ? null : v !== '0';
        }
        return next();
      },
    });
    this.pool.pool.on('connection', (conn) => {
      conn.query(SESSION_SQL, (err: Error | null) => {
        if (!err) return;
        this.logger.error(`Oturum ayarları yapılamadı: ${err.message}`);
        conn.destroy();
      });
    });
  }

  query<T = any>(text: string, params?: unknown[]): Promise<QueryResult<T>> {
    return run<T>(this.pool, text, params);
  }

  // Birden fazla yazma işlemini tek transaction içinde çalıştırır.
  async transaction<T>(fn: (client: DbClient) => Promise<T>): Promise<T> {
    const conn = await this.pool.getConnection();
    try {
      await conn.beginTransaction();
      const result = await fn({ query: (text, params) => run(conn, text, params) });
      await conn.commit();
      return result;
    } catch (err) {
      await this.rollback(conn);
      throw err;
    } finally {
      conn.release();
    }
  }

  // Bağlantı koptuysa ROLLBACK da hata verir; asıl hata gizlenmesin diye yalnızca bağlantı atılır.
  private async rollback(conn: PoolConnection) {
    try {
      await conn.rollback();
    } catch {
      conn.destroy();
    }
  }

  async onModuleDestroy() {
    await this.pool.end();
  }
}
