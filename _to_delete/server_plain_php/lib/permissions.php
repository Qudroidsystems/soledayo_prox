<?php
// Every permission a role can have. The super admin has them all.
// The apps read this list from the server, so new permissions appear in the role editor by themselves.

declare(strict_types=1);

const PERMISSIONS = [
    'Presenting' => [
        'live.control' => 'Put slides on the screens (go live, next, clear, black, logo)',
        'schedule.edit' => 'Build and change the service schedule',
        'bible.show' => 'Find and show Bible passages',
        'bible.versions' => 'Add and remove Bible versions',
        'songs.edit' => 'Add, edit and delete songs in the library',
        'media.manage' => 'Add and delete pictures, videos and presentations',
        'themes.edit' => 'Create and change slide themes',
        'outputs.manage' => 'Open, close and set up output screens',
        'led.control' => 'Control the LED wall and its zones',
        'timer.control' => 'Control the SOLEDAYO X timer from ProX',
        'stage.message' => 'Send messages to the stage display',
    ],
    'Departments' => [
        'submit.songs' => 'Send songs to the media team (choir, music team)',
        'submit.announcements' => 'Send announcements to the media team (ushers, admin)',
        'inbox.review' => 'Accept, edit or return songs and announcements sent in',
    ],
    'Messages' => [
        'chat.use' => 'Use the team chat',
        'chat.urgent' => 'Send urgent messages that alert the operators',
    ],
    'Administration' => [
        'users.manage' => 'Create accounts and give people roles',
        'roles.manage' => 'Create roles and choose their permissions',
        'programs.manage' => 'Create programmes (services, events)',
    ],
];

function all_permissions(): array
{
    $out = [];
    foreach (PERMISSIONS as $group) {
        foreach ($group as $key => $_) {
            $out[] = $key;
        }
    }
    return $out;
}

/** Keeps only permissions that exist (and removes duplicates). */
function clean_permissions($list): array
{
    if (!is_array($list)) {
        return [];
    }
    $known = array_flip(all_permissions());
    $out = [];
    foreach ($list as $p) {
        if (is_string($p) && isset($known[$p]) && !in_array($p, $out, true)) {
            $out[] = $p;
        }
    }
    return $out;
}

/** Ready-made roles offered when the server is installed (the super admin can change or delete them). */
const STARTER_ROLES = [
    ['Lead Operator', '#FFB020', 'Runs the presentation and the media team', [
        'live.control', 'schedule.edit', 'bible.show', 'bible.versions', 'songs.edit', 'media.manage', 'themes.edit', 'outputs.manage',
        'led.control', 'timer.control', 'stage.message', 'inbox.review', 'chat.use', 'chat.urgent',
    ]],
    ['Lyrics Operator', '#4FC3F7', 'Puts songs and scriptures on the screens', ['live.control', 'bible.show', 'stage.message', 'chat.use']],
    ['Pastor', '#B98CFF', 'Sends urgent messages and announcements', ['submit.announcements', 'chat.use', 'chat.urgent', 'stage.message']],
    ['Music Director', '#3DDC84', 'Sends songs and arrangements', ['submit.songs', 'chat.use']],
    ['Choir Member', '#3DDC84', 'Sends songs', ['submit.songs', 'chat.use']],
    ['Usher', '#FF9F7A', 'Sends announcements', ['submit.announcements', 'chat.use']],
];
