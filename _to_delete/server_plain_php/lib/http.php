<?php
// JSON in and out, errors, and CORS (so the apps on phones and laptops can call the server).

declare(strict_types=1);

function send_cors(): void
{
    header('Access-Control-Allow-Origin: *');
    header('Access-Control-Allow-Headers: Authorization, Content-Type');
    header('Access-Control-Allow-Methods: GET, POST, PATCH, DELETE, OPTIONS');
    header('Access-Control-Max-Age: 86400');
}

/** Sends [data] as JSON and stops. */
function json_out($data, int $status = 200): void
{
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    echo json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

/** Sends an error the apps can show: {"error": code, "message": "…"}. */
function json_error(int $status, string $code, string $message): void
{
    json_out(['error' => $code, 'message' => $message], $status);
}

/** The JSON body of the request (an empty array when there is none). */
function body(): array
{
    static $body = null;
    if ($body === null) {
        $raw = file_get_contents('php://input') ?: '';
        $body = $raw === '' ? [] : json_decode($raw, true);
        if (!is_array($body)) {
            json_error(400, 'bad_json', 'The request is not valid JSON.');
        }
    }
    return $body;
}

function str_in(array $b, string $key, int $max = 255, bool $required = false): ?string
{
    $v = $b[$key] ?? null;
    if ($v === null || (is_string($v) && trim($v) === '')) {
        if ($required) {
            json_error(422, 'missing_' . $key, ucfirst(str_replace('_', ' ', $key)) . ' is required.');
        }
        return null;
    }
    if (!is_string($v) && !is_numeric($v)) {
        json_error(422, 'bad_' . $key, ucfirst($key) . ' must be text.');
    }
    $v = trim((string)$v);
    if (mb_strlen($v) > $max) {
        json_error(422, 'long_' . $key, ucfirst($key) . " is too long (at most $max characters).");
    }
    return $v;
}

function int_in(array $b, string $key): ?int
{
    $v = $b[$key] ?? null;
    if ($v === null || $v === '') {
        return null;
    }
    if (!is_numeric($v)) {
        json_error(422, 'bad_' . $key, ucfirst($key) . ' must be a number.');
    }
    return (int)$v;
}

function client_ip(): string
{
    return substr((string)($_SERVER['REMOTE_ADDR'] ?? ''), 0, 64);
}

function valid_email(?string $e): string
{
    $e = mb_strtolower(trim((string)$e));
    if (!filter_var($e, FILTER_VALIDATE_EMAIL)) {
        json_error(422, 'bad_email', 'That email address does not look right.');
    }
    return $e;
}

function valid_password(string $pw): string
{
    if (mb_strlen($pw) < 8) {
        json_error(422, 'weak_password', 'The password needs at least 8 characters.');
    }
    if (mb_strlen($pw) > 200) {
        json_error(422, 'long_password', 'The password is too long.');
    }
    return $pw;
}
