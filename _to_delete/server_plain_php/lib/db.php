<?php
// Database connection and tables (MySQL / MariaDB on the hosting; SQLite for testing).

declare(strict_types=1);

function prox_config(): array
{
    static $config = null;
    if ($config === null) {
        $file = __DIR__ . '/../config.php';
        if (!is_file($file)) {
            json_error(503, 'not_configured', 'The server is not set up yet: copy config.sample.php to config.php and fill it in.');
        }
        $config = require $file;
    }
    return $config;
}

function db(): PDO
{
    static $pdo = null;
    if ($pdo === null) {
        $c = prox_config()['db'];
        try {
            $pdo = new PDO($c['dsn'], $c['user'] ?? null, $c['password'] ?? null, [
                PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
                PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
                PDO::ATTR_EMULATE_PREPARES => false,
            ]);
        } catch (PDOException $e) {
            json_error(503, 'database', 'Could not reach the database. Check config.php.');
        }
        if (db_driver($pdo) === 'sqlite') {
            $pdo->exec('PRAGMA foreign_keys = ON');
        }
    }
    return $pdo;
}

function db_driver(?PDO $pdo = null): string
{
    return ($pdo ?? db())->getAttribute(PDO::ATTR_DRIVER_NAME);
}

/** Runs a query with parameters and returns the statement. */
function q(string $sql, array $params = []): PDOStatement
{
    $st = db()->prepare($sql);
    $st->execute($params);
    return $st;
}

function q_one(string $sql, array $params = []): ?array
{
    $row = q($sql, $params)->fetch();
    return $row === false ? null : $row;
}

function q_all(string $sql, array $params = []): array
{
    return q($sql, $params)->fetchAll();
}

function now(): int
{
    return time();
}

/** Creates the tables if they are missing (safe to run again). */
function create_tables(): void
{
    $mysql = db_driver() === 'mysql';
    $id = $mysql ? 'INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY' : 'INTEGER PRIMARY KEY AUTOINCREMENT';
    $ref = $mysql ? 'INT UNSIGNED' : 'INTEGER';
    $text = $mysql ? 'MEDIUMTEXT' : 'TEXT';
    $str = fn(int $n) => $mysql ? "VARCHAR($n)" : 'TEXT';
    $engine = $mysql ? ' ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci' : '';

    $tables = [
        "CREATE TABLE IF NOT EXISTS users (
            id $id,
            email {$str(190)} NOT NULL UNIQUE,
            name {$str(120)} NOT NULL,
            department {$str(80)} NOT NULL DEFAULT '',
            password_hash {$str(255)} NOT NULL,
            is_super INT NOT NULL DEFAULT 0,
            active INT NOT NULL DEFAULT 1,
            created_at INT NOT NULL,
            last_login INT NULL
        )$engine",
        "CREATE TABLE IF NOT EXISTS roles (
            id $id,
            name {$str(80)} NOT NULL UNIQUE,
            description {$str(255)} NOT NULL DEFAULT '',
            color {$str(9)} NOT NULL DEFAULT '#4FC3F7',
            permissions $text NOT NULL,
            created_at INT NOT NULL
        )$engine",
        "CREATE TABLE IF NOT EXISTS programs (
            id $id,
            name {$str(120)} NOT NULL,
            description {$str(255)} NOT NULL DEFAULT '',
            active INT NOT NULL DEFAULT 1,
            created_at INT NOT NULL
        )$engine",
        "CREATE TABLE IF NOT EXISTS user_roles (
            id $id,
            user_id $ref NOT NULL,
            role_id $ref NOT NULL,
            program_id $ref NULL,
            starts_at INT NULL,
            ends_at INT NULL,
            created_at INT NOT NULL,
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
            FOREIGN KEY (role_id) REFERENCES roles(id) ON DELETE CASCADE,
            FOREIGN KEY (program_id) REFERENCES programs(id) ON DELETE CASCADE
        )$engine",
        "CREATE TABLE IF NOT EXISTS sessions (
            id $id,
            user_id $ref NOT NULL,
            token_hash {$str(64)} NOT NULL UNIQUE,
            device {$str(120)} NOT NULL DEFAULT '',
            created_at INT NOT NULL,
            expires_at INT NOT NULL,
            last_seen INT NOT NULL,
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        )$engine",
        "CREATE TABLE IF NOT EXISTS login_attempts (
            id $id,
            ip {$str(64)} NOT NULL,
            email {$str(190)} NOT NULL,
            at INT NOT NULL
        )$engine",
        "CREATE TABLE IF NOT EXISTS settings (
            name {$str(64)} NOT NULL PRIMARY KEY,
            value $text NOT NULL
        )$engine",
    ];
    foreach ($tables as $sql) {
        db()->exec($sql);
    }
}

function setting(string $name, ?string $default = null): ?string
{
    $row = q_one('SELECT value FROM settings WHERE name = ?', [$name]);
    return $row['value'] ?? $default;
}

function set_setting(string $name, string $value): void
{
    if (q_one('SELECT name FROM settings WHERE name = ?', [$name])) {
        q('UPDATE settings SET value = ? WHERE name = ?', [$value, $name]);
    } else {
        q('INSERT INTO settings (name, value) VALUES (?, ?)', [$name, $value]);
    }
}
