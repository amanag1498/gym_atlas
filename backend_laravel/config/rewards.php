<?php

return [
    // Keep awards dormant until the member and gym-owner surfaces are ready.
    'enabled' => (bool) env('MEMBER_REWARDS_ENABLED', false),
    'gym_default_enabled' => false,
    'launch_at' => env('MEMBER_REWARDS_LAUNCH_AT'), // Asia/Kolkata local time
    'timezone' => 'Asia/Kolkata',
];
