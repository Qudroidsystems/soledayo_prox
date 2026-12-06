<?php
// SOLEDAYO ProX server — first-time setup page. Open it once in a browser after uploading:
//   https://your-site/prox/install.php
// It creates the tables and the super admin account, and then refuses to run again.

declare(strict_types=1);

require __DIR__ . '/lib/http.php';
require __DIR__ . '/lib/db.php';
require __DIR__ . '/lib/permissions.php';
require __DIR__ . '/lib/auth.php';
require __DIR__ . '/lib/setup.php';

// Errors from the setup functions come back as JSON; show them as a page instead.
$message = null;
$done = false;
if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST' && !is_installed()) {
    ob_start();
    register_shutdown_function(function () {
        $out = ob_get_clean();
        $data = json_decode((string)$out, true);
        header('Content-Type: text/html; charset=utf-8', true);
        http_response_code(200);
        $ok = is_array($data) && isset($data['token']);
        page($ok ? 'The server is ready. Sign in from SOLEDAYO ProX with the email and password you chose.'
            : ('Not done: ' . htmlspecialchars((string)($data['message'] ?? 'something went wrong'))), $ok);
    });
    json_out(install_server((string)($_POST['name'] ?? ''), (string)($_POST['email'] ?? ''), (string)($_POST['password'] ?? '')));
    exit;
}
page(is_installed() ? 'This server is already set up.' : null, is_installed());

function page(?string $message, bool $done): void
{
    $church = htmlspecialchars((string)(prox_config()['church'] ?? ''));
    echo '<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
        . '<title>SOLEDAYO ProX · Setup</title><style>body{margin:0;background:#0A0E13;color:#E7EDF4;font-family:-apple-system,system-ui,sans-serif}'
        . '.w{max-width:420px;margin:8vh auto;padding:24px;background:#111821;border:1px solid #2A3644;border-radius:14px}'
        . 'h1{font-weight:300;letter-spacing:.18em;font-size:18px}h1 b{color:#FFB020;letter-spacing:0}label{display:block;margin:14px 0 6px;color:#93A1B2;font-size:13px}'
        . 'input{width:100%;box-sizing:border-box;padding:12px;border-radius:8px;border:1px solid #2A3644;background:#18212C;color:#E7EDF4;font-size:15px}'
        . 'button{margin-top:18px;width:100%;padding:13px;border:0;border-radius:8px;background:#FFB020;color:#111;font-weight:700;font-size:15px}'
        . '.m{margin-top:14px;padding:12px;border-radius:8px;background:#18212C}</style></head><body><div class="w">'
        . '<h1>SOLEDAYO PRO<b>X</b> · server</h1><p style="color:#93A1B2">' . $church . '</p>';
    if ($message !== null) {
        echo '<div class="m">' . $message . '</div>';
    }
    if (!$done) {
        echo '<form method="post"><p>Create the <b>super admin</b> account. It can create everyone else\'s account and choose their roles.</p>'
            . '<label for="n">Your name</label><input id="n" name="name" required maxlength="120">'
            . '<label for="e">Email</label><input id="e" name="email" type="email" required>'
            . '<label for="p">Password (at least 8 characters)</label><input id="p" name="password" type="password" minlength="8" required>'
            . '<button type="submit">Set up the server</button></form>';
    }
    echo '</div></body></html>';
}
