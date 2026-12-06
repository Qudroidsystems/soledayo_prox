<?php
// SOLEDAYO ProX server — settings. Copy this file to config.php and fill it in.
// Never share config.php: it holds the database password.
return [
    // MySQL / MariaDB from your hosting control panel (cPanel › MySQL Databases).
    'db' => [
        'dsn' => 'mysql:host=localhost;dbname=CPANELUSER_prox;charset=utf8mb4',
        'user' => 'CPANELUSER_prox',
        'password' => 'CHANGE-ME',
    ],
    // For testing on a computer without MySQL: 'dsn' => 'sqlite:' . __DIR__ . '/data/prox.sqlite'

    // How long a sign-in lasts before the app asks again (days).
    'session_days' => 30,

    // The church's name, shown in the apps.
    'church' => 'THE EXPRESSION CHURCH',
];
