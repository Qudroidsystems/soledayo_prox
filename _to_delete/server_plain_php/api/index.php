<?php
// SOLEDAYO ProX server API.
// Called by the apps as  https://your-site/prox/api/index.php/<path>   (or /api/<path> where rewriting works).

declare(strict_types=1);

require __DIR__ . '/../lib/http.php';
require __DIR__ . '/../lib/db.php';
require __DIR__ . '/../lib/permissions.php';
require __DIR__ . '/../lib/auth.php';
require __DIR__ . '/../lib/setup.php';

const PROX_SERVER_VERSION = '1.0.0';

send_cors();
$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
if ($method === 'OPTIONS') {
    http_response_code(204);
    exit;
}

$path = $_SERVER['PATH_INFO'] ?? '';
if ($path === '' && isset($_GET['r'])) {
    $path = (string)$_GET['r']; // hosts without PATH_INFO: index.php?r=/auth/login
}
$path = '/' . trim($path, '/');
$parts = $path === '/' ? [] : explode('/', trim($path, '/'));

try {
    route($method, $parts);
} catch (PDOException $e) {
    $dup = str_contains($e->getMessage(), 'UNIQUE') || str_contains($e->getMessage(), 'Duplicate');
    json_error($dup ? 409 : 500, $dup ? 'exists' : 'database', $dup ? 'That already exists (the email or name is taken).' : 'A database error happened.');
}

function route(string $m, array $p): void
{
    $r = $p[0] ?? '';
    $id = isset($p[1]) && ctype_digit($p[1]) ? (int)$p[1] : null;
    $sub = $p[2] ?? null;

    switch (true) {
        // ---------------------------------------------------------------- server
        case $r === '' || $r === 'health':
            $installed = is_installed();
            json_out(['ok' => true, 'app' => 'SOLEDAYO ProX server', 'version' => PROX_SERVER_VERSION, 'installed' => $installed,
                'church' => prox_config()['church'] ?? '', 'time' => now()]);
        case $r === 'setup' && $m === 'POST':
            $b = body();
            json_out(install_server(str_in($b, 'name', 120, true), str_in($b, 'email', 190, true), (string)($b['password'] ?? '')), 201);

        // ---------------------------------------------------------------- signing in
        case $r === 'auth' && ($p[1] ?? '') === 'login' && $m === 'POST':
            $b = body();
            json_out(login(str_in($b, 'email', 190, true), (string)($b['password'] ?? ''), str_in($b, 'device', 120) ?? ''));
        case $r === 'auth' && ($p[1] ?? '') === 'logout' && $m === 'POST':
            $u = require_user();
            q('DELETE FROM sessions WHERE id = ?', [$u['_session_id']]);
            json_out(['ok' => true]);
        case $r === 'me' && $m === 'GET' && !isset($p[1]):
            json_out(me_payload(require_user()));
        case $r === 'me' && ($p[1] ?? '') === 'password' && $m === 'POST':
            change_own_password();
        case $r === 'permissions' && $m === 'GET':
            require_user();
            $groups = [];
            foreach (PERMISSIONS as $group => $items) {
                $list = [];
                foreach ($items as $key => $label) {
                    $list[] = ['key' => $key, 'label' => $label];
                }
                $groups[] = ['group' => $group, 'permissions' => $list];
            }
            json_out(['groups' => $groups]);

        // ---------------------------------------------------------------- users
        case $r === 'users' && $id === null && $m === 'GET':
            require_perm('users.manage');
            $users = array_map('user_public', q_all('SELECT * FROM users ORDER BY name'));
            foreach ($users as &$u) {
                $u['roles'] = assignments_of($u['id']);
            }
            json_out(['users' => $users]);
        case $r === 'users' && $id === null && $m === 'POST':
            json_out(create_user(require_perm('users.manage')), 201);
        case $r === 'users' && $id !== null && $sub === null && $m === 'PATCH':
            json_out(update_user(require_perm('users.manage'), $id));
        case $r === 'users' && $id !== null && $sub === null && $m === 'DELETE':
            delete_user(require_perm('users.manage'), $id);
        case $r === 'users' && $id !== null && $sub === 'password' && $m === 'POST':
            reset_password(require_perm('users.manage'), $id);
        case $r === 'users' && $id !== null && $sub === 'roles' && $m === 'GET':
            require_perm('users.manage');
            json_out(['roles' => assignments_of($id)]);
        case $r === 'users' && $id !== null && $sub === 'roles' && $m === 'POST':
            json_out(assign_role(require_perm('users.manage'), $id), 201);
        case $r === 'assignments' && $id !== null && $m === 'DELETE':
            require_perm('users.manage');
            q('DELETE FROM user_roles WHERE id = ?', [$id]);
            json_out(['ok' => true]);

        // ---------------------------------------------------------------- roles
        case $r === 'roles' && $id === null && $m === 'GET':
            require_user(); // everyone may see role names (chat, inbox)
            json_out(['roles' => array_map('role_public', q_all('SELECT * FROM roles ORDER BY name'))]);
        case $r === 'roles' && $id === null && $m === 'POST':
            require_perm('roles.manage');
            json_out(save_role(null), 201);
        case $r === 'roles' && $id !== null && $m === 'PATCH':
            require_perm('roles.manage');
            json_out(save_role($id));
        case $r === 'roles' && $id !== null && $m === 'DELETE':
            require_perm('roles.manage');
            q('DELETE FROM roles WHERE id = ?', [$id]);
            json_out(['ok' => true]);

        // ---------------------------------------------------------------- programmes
        case $r === 'programs' && $id === null && $m === 'GET':
            require_user();
            json_out(['programs' => array_map('program_public', q_all('SELECT * FROM programs ORDER BY active DESC, name'))]);
        case $r === 'programs' && $id === null && $m === 'POST':
            require_perm('programs.manage');
            json_out(save_program(null), 201);
        case $r === 'programs' && $id !== null && $m === 'PATCH':
            require_perm('programs.manage');
            json_out(save_program($id));
        case $r === 'programs' && $id !== null && $m === 'DELETE':
            require_perm('programs.manage');
            q('DELETE FROM programs WHERE id = ?', [$id]);
            json_out(['ok' => true]);
    }
    json_error(404, 'not_found', 'No such address on this server.');
}

// ==================================================================== users

function supers_left(?int $except = null): int
{
    return (int)q_one('SELECT COUNT(*) AS n FROM users WHERE is_super = 1 AND active = 1 AND id <> ?', [$except ?? 0])['n'];
}

function create_user(array $by): array
{
    $b = body();
    $super = !empty($b['is_super']);
    if ($super && (int)$by['is_super'] !== 1) {
        json_error(403, 'not_allowed', 'Only a super admin can make another super admin.');
    }
    q('INSERT INTO users (email, name, department, password_hash, is_super, active, created_at) VALUES (?, ?, ?, ?, ?, 1, ?)', [
        valid_email(str_in($b, 'email', 190, true)),
        str_in($b, 'name', 120, true),
        str_in($b, 'department', 80) ?? '',
        password_hash(valid_password((string)($b['password'] ?? '')), PASSWORD_DEFAULT),
        $super ? 1 : 0,
        now(),
    ]);
    $u = user_public(q_one('SELECT * FROM users WHERE id = ?', [(int)db()->lastInsertId()]));
    $u['roles'] = [];
    return $u;
}

function update_user(array $by, int $id): array
{
    $u = q_one('SELECT * FROM users WHERE id = ?', [$id]) ?? json_error(404, 'not_found', 'No such account.');
    $b = body();
    $targetSuper = (int)$u['is_super'] === 1;
    if ($targetSuper && (int)$by['is_super'] !== 1) {
        json_error(403, 'not_allowed', 'Only a super admin can change a super admin.');
    }
    $fields = [];
    if (array_key_exists('name', $b)) {
        $fields['name'] = str_in($b, 'name', 120, true);
    }
    if (array_key_exists('email', $b)) {
        $fields['email'] = valid_email(str_in($b, 'email', 190, true));
    }
    if (array_key_exists('department', $b)) {
        $fields['department'] = str_in($b, 'department', 80) ?? '';
    }
    if (array_key_exists('active', $b)) {
        $active = !empty($b['active']);
        if (!$active && $targetSuper && supers_left($id) === 0) {
            json_error(409, 'last_super', 'This is the last super admin: make someone else super admin first.');
        }
        if (!$active && $id === (int)$by['id']) {
            json_error(409, 'self', 'You cannot switch off your own account.');
        }
        $fields['active'] = $active ? 1 : 0;
    }
    if (array_key_exists('is_super', $b)) {
        if ((int)$by['is_super'] !== 1) {
            json_error(403, 'not_allowed', 'Only a super admin can make or remove a super admin.');
        }
        $super = !empty($b['is_super']);
        if (!$super && $targetSuper && supers_left($id) === 0) {
            json_error(409, 'last_super', 'This is the last super admin: make someone else super admin first.');
        }
        $fields['is_super'] = $super ? 1 : 0;
    }
    if ($fields) {
        $set = implode(', ', array_map(fn($k) => "$k = ?", array_keys($fields)));
        q("UPDATE users SET $set WHERE id = ?", [...array_values($fields), $id]);
        if (isset($fields['active']) && $fields['active'] === 0) {
            q('DELETE FROM sessions WHERE user_id = ?', [$id]); // signs them out everywhere
        }
    }
    $out = user_public(q_one('SELECT * FROM users WHERE id = ?', [$id]));
    $out['roles'] = assignments_of($id);
    return $out;
}

function delete_user(array $by, int $id): void
{
    $u = q_one('SELECT * FROM users WHERE id = ?', [$id]) ?? json_error(404, 'not_found', 'No such account.');
    if ($id === (int)$by['id']) {
        json_error(409, 'self', 'You cannot delete your own account.');
    }
    if ((int)$u['is_super'] === 1) {
        if ((int)$by['is_super'] !== 1) {
            json_error(403, 'not_allowed', 'Only a super admin can delete a super admin.');
        }
        if (supers_left($id) === 0) {
            json_error(409, 'last_super', 'This is the last super admin.');
        }
    }
    q('DELETE FROM users WHERE id = ?', [$id]);
    json_out(['ok' => true]);
}

function reset_password(array $by, int $id): void
{
    $u = q_one('SELECT * FROM users WHERE id = ?', [$id]) ?? json_error(404, 'not_found', 'No such account.');
    if ((int)$u['is_super'] === 1 && (int)$by['is_super'] !== 1) {
        json_error(403, 'not_allowed', 'Only a super admin can reset a super admin\'s password.');
    }
    $pw = valid_password((string)(body()['password'] ?? ''));
    q('UPDATE users SET password_hash = ? WHERE id = ?', [password_hash($pw, PASSWORD_DEFAULT), $id]);
    q('DELETE FROM sessions WHERE user_id = ?', [$id]);
    json_out(['ok' => true]);
}

function change_own_password(): void
{
    $u = require_user();
    $b = body();
    if (!password_verify((string)($b['current'] ?? ''), $u['password_hash'])) {
        json_error(403, 'wrong_password', 'The current password is not right.');
    }
    $pw = valid_password((string)($b['password'] ?? ''));
    q('UPDATE users SET password_hash = ? WHERE id = ?', [password_hash($pw, PASSWORD_DEFAULT), $u['id']]);
    q('DELETE FROM sessions WHERE user_id = ? AND id <> ?', [$u['id'], $u['_session_id']]); // other devices sign in again
    json_out(['ok' => true]);
}

// ==================================================================== roles and who holds them

function role_public(array $r): array
{
    return [
        'id' => (int)$r['id'],
        'name' => $r['name'],
        'description' => $r['description'],
        'color' => $r['color'],
        'permissions' => clean_permissions(json_decode($r['permissions'], true)),
        'members' => (int)q_one('SELECT COUNT(DISTINCT user_id) AS n FROM user_roles WHERE role_id = ?', [$r['id']])['n'],
    ];
}

function save_role(?int $id): array
{
    $b = body();
    if ($id !== null && !q_one('SELECT id FROM roles WHERE id = ?', [$id])) {
        json_error(404, 'not_found', 'No such role.');
    }
    $color = str_in($b, 'color', 9) ?? '#4FC3F7';
    if (!preg_match('/^#[0-9a-fA-F]{6}$/', $color)) {
        $color = '#4FC3F7';
    }
    if ($id === null) {
        q('INSERT INTO roles (name, description, color, permissions, created_at) VALUES (?, ?, ?, ?, ?)', [
            str_in($b, 'name', 80, true), str_in($b, 'description', 255) ?? '', $color, json_encode(clean_permissions($b['permissions'] ?? [])), now(),
        ]);
        $id = (int)db()->lastInsertId();
    } else {
        $fields = [];
        if (array_key_exists('name', $b)) {
            $fields['name'] = str_in($b, 'name', 80, true);
        }
        if (array_key_exists('description', $b)) {
            $fields['description'] = str_in($b, 'description', 255) ?? '';
        }
        if (array_key_exists('color', $b)) {
            $fields['color'] = $color;
        }
        if (array_key_exists('permissions', $b)) {
            $fields['permissions'] = json_encode(clean_permissions($b['permissions']));
        }
        if ($fields) {
            $set = implode(', ', array_map(fn($k) => "$k = ?", array_keys($fields)));
            q("UPDATE roles SET $set WHERE id = ?", [...array_values($fields), $id]);
        }
    }
    return role_public(q_one('SELECT * FROM roles WHERE id = ?', [$id]));
}

function assignments_of(int $userId): array
{
    $rows = q_all(
        'SELECT ur.id, ur.role_id, r.name AS role_name, r.color, ur.program_id, p.name AS program_name, ur.starts_at, ur.ends_at
           FROM user_roles ur JOIN roles r ON r.id = ur.role_id LEFT JOIN programs p ON p.id = ur.program_id
          WHERE ur.user_id = ? ORDER BY r.name',
        [$userId]
    );
    return array_map(fn($a) => [
        'id' => (int)$a['id'],
        'role_id' => (int)$a['role_id'],
        'role_name' => $a['role_name'],
        'color' => $a['color'],
        'program_id' => $a['program_id'] === null ? null : (int)$a['program_id'],
        'program_name' => $a['program_name'],
        'starts_at' => $a['starts_at'] === null ? null : (int)$a['starts_at'],
        'ends_at' => $a['ends_at'] === null ? null : (int)$a['ends_at'],
    ], $rows);
}

/** Gives someone a role: for every programme or one ([program_id]), optionally only between two dates. */
function assign_role(array $by, int $userId): array
{
    if (!q_one('SELECT id FROM users WHERE id = ?', [$userId])) {
        json_error(404, 'not_found', 'No such account.');
    }
    $b = body();
    $roleId = int_in($b, 'role_id') ?? json_error(422, 'missing_role_id', 'Choose a role.');
    if (!q_one('SELECT id FROM roles WHERE id = ?', [$roleId])) {
        json_error(404, 'not_found', 'No such role.');
    }
    $programId = int_in($b, 'program_id');
    if ($programId !== null && !q_one('SELECT id FROM programs WHERE id = ?', [$programId])) {
        json_error(404, 'not_found', 'No such programme.');
    }
    $starts = int_in($b, 'starts_at');
    $ends = int_in($b, 'ends_at');
    if ($starts !== null && $ends !== null && $ends < $starts) {
        json_error(422, 'bad_dates', 'The end date is before the start date.');
    }
    q('INSERT INTO user_roles (user_id, role_id, program_id, starts_at, ends_at, created_at) VALUES (?, ?, ?, ?, ?, ?)',
        [$userId, $roleId, $programId, $starts, $ends, now()]);
    return ['roles' => assignments_of($userId)];
}

// ==================================================================== programmes

function program_public(array $p): array
{
    return ['id' => (int)$p['id'], 'name' => $p['name'], 'description' => $p['description'], 'active' => (int)$p['active'] === 1];
}

function save_program(?int $id): array
{
    $b = body();
    if ($id === null) {
        q('INSERT INTO programs (name, description, active, created_at) VALUES (?, ?, 1, ?)',
            [str_in($b, 'name', 120, true), str_in($b, 'description', 255) ?? '', now()]);
        $id = (int)db()->lastInsertId();
    } else {
        if (!q_one('SELECT id FROM programs WHERE id = ?', [$id])) {
            json_error(404, 'not_found', 'No such programme.');
        }
        $fields = [];
        if (array_key_exists('name', $b)) {
            $fields['name'] = str_in($b, 'name', 120, true);
        }
        if (array_key_exists('description', $b)) {
            $fields['description'] = str_in($b, 'description', 255) ?? '';
        }
        if (array_key_exists('active', $b)) {
            $fields['active'] = !empty($b['active']) ? 1 : 0;
        }
        if ($fields) {
            $set = implode(', ', array_map(fn($k) => "$k = ?", array_keys($fields)));
            q("UPDATE programs SET $set WHERE id = ?", [...array_values($fields), $id]);
        }
    }
    return program_public(q_one('SELECT * FROM programs WHERE id = ?', [$id]));
}
