<?php
// Signing in, sessions (one per device), and who may do what.

declare(strict_types=1);

const MAX_ATTEMPTS = 8; // wrong passwords allowed per 15 minutes, per address and per account

function hash_token(string $token): string
{
    return hash('sha256', $token);
}

function user_public(array $u): array
{
    return [
        'id' => (int)$u['id'],
        'email' => $u['email'],
        'name' => $u['name'],
        'department' => $u['department'],
        'is_super' => (int)$u['is_super'] === 1,
        'active' => (int)$u['active'] === 1,
        'created_at' => (int)$u['created_at'],
        'last_login' => $u['last_login'] === null ? null : (int)$u['last_login'],
    ];
}

/** Checks the email and password; returns a new session token and the account. */
function login(string $email, string $password, string $device): array
{
    $email = mb_strtolower(trim($email));
    $since = now() - 15 * 60;
    $byIp = (int)q_one('SELECT COUNT(*) AS n FROM login_attempts WHERE ip = ? AND at > ?', [client_ip(), $since])['n'];
    $byEmail = (int)q_one('SELECT COUNT(*) AS n FROM login_attempts WHERE email = ? AND at > ?', [$email, $since])['n'];
    if ($byIp >= MAX_ATTEMPTS * 3 || $byEmail >= MAX_ATTEMPTS) {
        json_error(429, 'too_many_attempts', 'Too many wrong passwords. Wait 15 minutes and try again.');
    }

    $u = q_one('SELECT * FROM users WHERE email = ?', [$email]);
    if (!$u || !password_verify($password, $u['password_hash'])) {
        q('INSERT INTO login_attempts (ip, email, at) VALUES (?, ?, ?)', [client_ip(), $email, now()]);
        json_error(401, 'wrong_login', 'The email or password is not right.');
    }
    if ((int)$u['active'] !== 1) {
        json_error(403, 'disabled', 'This account has been switched off. Ask the administrator.');
    }
    if (password_needs_rehash($u['password_hash'], PASSWORD_DEFAULT)) {
        q('UPDATE users SET password_hash = ? WHERE id = ?', [password_hash($password, PASSWORD_DEFAULT), $u['id']]);
    }
    q('DELETE FROM login_attempts WHERE email = ? OR at < ?', [$email, $since]);

    $token = bin2hex(random_bytes(32));
    $days = (int)(prox_config()['session_days'] ?? 30);
    q('INSERT INTO sessions (user_id, token_hash, device, created_at, expires_at, last_seen) VALUES (?, ?, ?, ?, ?, ?)',
        [$u['id'], hash_token($token), mb_substr($device, 0, 120), now(), now() + $days * 86400, now()]);
    q('UPDATE users SET last_login = ? WHERE id = ?', [now(), $u['id']]);
    return ['token' => $token, 'me' => me_payload($u)];
}

function bearer_token(): ?string
{
    $h = $_SERVER['HTTP_AUTHORIZATION'] ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? '';
    if ($h === '' && function_exists('getallheaders')) {
        foreach (getallheaders() as $k => $v) {
            if (strtolower($k) === 'authorization') {
                $h = $v;
            }
        }
    }
    return preg_match('/^Bearer\s+([a-f0-9]{64})$/i', trim($h), $m) ? strtolower($m[1]) : null;
}

/** The signed-in account, or a 401 error. */
function require_user(): array
{
    static $user = null;
    if ($user !== null) {
        return $user;
    }
    $token = bearer_token();
    if ($token === null) {
        json_error(401, 'signed_out', 'Please sign in.');
    }
    $s = q_one('SELECT * FROM sessions WHERE token_hash = ? AND expires_at > ?', [hash_token($token), now()]);
    if (!$s) {
        json_error(401, 'signed_out', 'Your sign-in has expired. Please sign in again.');
    }
    $u = q_one('SELECT * FROM users WHERE id = ?', [$s['user_id']]);
    if (!$u || (int)$u['active'] !== 1) {
        json_error(401, 'signed_out', 'This account has been switched off.');
    }
    if ((int)$s['last_seen'] < now() - 60) {
        q('UPDATE sessions SET last_seen = ? WHERE id = ?', [now(), $s['id']]);
    }
    $u['_session_id'] = (int)$s['id'];
    return $user = $u;
}

/** The roles someone holds right now: each with its programme (null = every programme) and dates. */
function active_roles(int $userId): array
{
    $t = now();
    return q_all(
        'SELECT ur.id AS assignment_id, r.id, r.name, r.color, r.permissions, ur.program_id, p.name AS program_name, ur.starts_at, ur.ends_at
           FROM user_roles ur
           JOIN roles r ON r.id = ur.role_id
           LEFT JOIN programs p ON p.id = ur.program_id
          WHERE ur.user_id = ?
            AND (ur.starts_at IS NULL OR ur.starts_at <= ?)
            AND (ur.ends_at IS NULL OR ur.ends_at >= ?)
          ORDER BY r.name',
        [$userId, $t, $t]
    );
}

/**
 * What someone may do: a list of {program_id, permissions}. program_id null = in every programme.
 * The super admin gets one grant with "*".
 */
function grants(array $u): array
{
    if ((int)$u['is_super'] === 1) {
        return [['program_id' => null, 'permissions' => ['*']]];
    }
    $by = [];
    foreach (active_roles((int)$u['id']) as $r) {
        $key = $r['program_id'] === null ? 'all' : (string)(int)$r['program_id'];
        $perms = clean_permissions(json_decode($r['permissions'], true));
        $by[$key] = array_values(array_unique(array_merge($by[$key] ?? [], $perms)));
    }
    $out = [];
    foreach ($by as $key => $perms) {
        $out[] = ['program_id' => $key === 'all' ? null : (int)$key, 'permissions' => $perms];
    }
    return $out;
}

/** May [u] do [perm] (in [programId], or anywhere when null)? */
function can(array $u, string $perm, ?int $programId = null): bool
{
    foreach (grants($u) as $g) {
        $applies = $g['program_id'] === null || ($programId !== null && $g['program_id'] === $programId);
        if ($applies && (in_array('*', $g['permissions'], true) || in_array($perm, $g['permissions'], true))) {
            return true;
        }
    }
    return false;
}

/** Stops with 403 unless the signed-in person may do [perm] everywhere. */
function require_perm(string $perm): array
{
    $u = require_user();
    if (!can($u, $perm)) {
        json_error(403, 'not_allowed', 'Your role does not allow this.');
    }
    return $u;
}

function me_payload(array $u): array
{
    $roles = [];
    foreach (((int)$u['is_super'] === 1 ? [] : active_roles((int)$u['id'])) as $r) {
        $roles[] = [
            'id' => (int)$r['id'],
            'name' => $r['name'],
            'color' => $r['color'],
            'program_id' => $r['program_id'] === null ? null : (int)$r['program_id'],
            'program_name' => $r['program_name'],
            'starts_at' => $r['starts_at'] === null ? null : (int)$r['starts_at'],
            'ends_at' => $r['ends_at'] === null ? null : (int)$r['ends_at'],
        ];
    }
    return [
        'user' => user_public($u),
        'grants' => grants($u),
        'roles' => $roles,
        'church' => prox_config()['church'] ?? '',
        'server_time' => now(),
    ];
}
