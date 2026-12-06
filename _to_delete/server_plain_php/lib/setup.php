<?php
// First-time setup: tables, starter roles, and the super admin account.

declare(strict_types=1);

function is_installed(): bool
{
    try {
        return (int)(q_one('SELECT COUNT(*) AS n FROM users')['n'] ?? 0) > 0;
    } catch (PDOException $e) {
        return false; // tables not created yet
    }
}

/**
 * Creates everything and the first account (the super admin). Only works while there are no accounts,
 * so nobody can use it later to make themselves an administrator.
 * Returns a sign-in for the new super admin.
 */
function install_server(string $name, string $email, string $password): array
{
    create_tables();
    if (is_installed()) {
        json_error(409, 'installed', 'The server is already set up. Sign in with the super admin account.');
    }
    $email = valid_email($email);
    valid_password($password);
    db()->beginTransaction();
    foreach (STARTER_ROLES as [$roleName, $color, $description, $perms]) {
        if (!q_one('SELECT id FROM roles WHERE name = ?', [$roleName])) {
            q('INSERT INTO roles (name, description, color, permissions, created_at) VALUES (?, ?, ?, ?, ?)',
                [$roleName, $description, $color, json_encode($perms), now()]);
        }
    }
    q('INSERT INTO users (email, name, department, password_hash, is_super, active, created_at) VALUES (?, ?, ?, ?, 1, 1, ?)',
        [$email, $name, 'Media', password_hash($password, PASSWORD_DEFAULT), now()]);
    set_setting('installed_at', (string)now());
    db()->commit();
    return login($email, $password, 'Setup');
}
