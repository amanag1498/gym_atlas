<?php

namespace App\Services\Platform;

use App\Models\PlatformSetting;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Schema;

class PlatformSettingService
{
    /**
     * @return array<string, mixed>
     */
    public function all(): array
    {
        if (! Schema::hasTable('platform_settings')) {
            return $this->defaults();
        }

        $stored = PlatformSetting::query()
            ->get()
            ->mapWithKeys(fn (PlatformSetting $setting) => [$setting->key => $setting->value['value'] ?? null])
            ->all();

        unset($stored['demo_admin_login_code_hash']);

        return array_merge($this->defaults(), $stored, [
            'demo_admin_login_code_configured' => $this->adminDemoCodeHash() !== null,
        ]);
    }

    /**
     * @param  array<string, mixed>  $values
     */
    public function update(array $values): array
    {
        if (! Schema::hasTable('platform_settings')) {
            return array_merge($this->defaults(), $values);
        }

        foreach ($values as $key => $value) {
            if ($key === 'demo_admin_login_code') {
                if (trim((string) $value) === '') {
                    continue;
                }
                $key = 'demo_admin_login_code_hash';
                $value = Hash::make((string) $value);
            }
            PlatformSetting::query()->updateOrCreate(
                ['key' => $key],
                ['value' => ['value' => $value]],
            );
        }

        return $this->all();
    }

    public function adminDemoCodeHash(): ?string
    {
        if (! Schema::hasTable('platform_settings')) {
            return null;
        }

        return PlatformSetting::query()
            ->where('key', 'demo_admin_login_code_hash')
            ->first()?->value['value'] ?? null;
    }

    /**
     * @return array<string, mixed>
     */
    private function defaults(): array
    {
        return [
            'support_email' => null,
            'support_phone' => null,
            'privacy_policy_url' => null,
            'terms_url' => null,
            'default_commission_percentage' => null,
            'promoted_listing_price' => null,
            'featured_listing_price' => null,
            'app_banners_placeholder' => null,
            'feature_flags_placeholder' => null,
            'transactional_email_enabled' => true,
            'demo_login_enabled' => false,
            'demo_member_login_email' => null,
            'demo_trainer_login_email' => null,
            'demo_admin_login_enabled' => false,
            'demo_admin_login_email' => null,
            'demo_admin_login_code_configured' => false,
            'maintenance_mode_enabled' => false,
            'maintenance_title' => 'A quick tune-up is underway',
            'maintenance_message' => 'Atlas is temporarily unavailable while we make things better. Please try again shortly.',
            'force_upgrade_enabled' => false,
            'member_android_min_build' => 1,
            'member_android_min_version' => '1.0.0',
            'member_android_store_url' => 'https://play.google.com/store/apps/details?id=com.techybugs.gymatlas.member',
            'member_ios_min_build' => 1,
            'member_ios_min_version' => '1.0.0',
            'member_ios_store_url' => 'https://apps.apple.com/in/app/gym-atlas-fitness-workouts/id6796442492',
            'trainer_android_min_build' => 1,
            'trainer_android_min_version' => '1.0.0',
            'trainer_android_store_url' => 'https://play.google.com/store/apps/details?id=com.techybugs.gymatlas.trainer',
            'trainer_ios_min_build' => 1,
            'trainer_ios_min_version' => '1.0.0',
            'trainer_ios_store_url' => 'https://apps.apple.com/in/app/gym-atlas-coach/id6796442592',
            'admin_android_min_build' => 1,
            'admin_android_min_version' => '1.0.0',
            'admin_android_store_url' => 'https://play.google.com/store/apps/details?id=com.techybugs.gymatlas.admin',
            'admin_ios_min_build' => 1,
            'admin_ios_min_version' => '1.0.0',
            'admin_ios_store_url' => 'https://apps.apple.com/in/app/id6844947470',
            'upgrade_title' => 'Update Atlas to continue',
            'upgrade_message' => 'A newer version is required to keep your account secure and your experience running smoothly.',
        ];
    }

    /**
     * @return array{member: array{android: ?string, ios: ?string}, trainer: array{android: ?string, ios: ?string}, admin: array{android: ?string, ios: ?string}}
     */
    public function publicStoreUrls(): array
    {
        try {
            $values = $this->all();
        } catch (\Throwable) {
            $values = $this->defaults();
        }

        $normalize = static function (mixed $url): ?string {
            $trimmed = trim((string) ($url ?? ''));

            return $trimmed !== '' ? $trimmed : null;
        };

        return [
            'member' => [
                'android' => $normalize($values['member_android_store_url'] ?? null),
                'ios' => $normalize($values['member_ios_store_url'] ?? null),
            ],
            'trainer' => [
                'android' => $normalize($values['trainer_android_store_url'] ?? null),
                'ios' => $normalize($values['trainer_ios_store_url'] ?? null),
            ],
            'admin' => [
                'android' => $normalize($values['admin_android_store_url'] ?? null),
                'ios' => $normalize($values['admin_ios_store_url'] ?? null),
            ],
        ];
    }

    /**
     * @return array<string, mixed>
     */
    public function publicAppConfig(string $appType, string $platform, int $currentBuild = 0): array
    {
        $values = $this->all();
        $appType = in_array($appType, ['member', 'trainer', 'admin'], true) ? $appType : 'member';
        $platform = in_array($platform, ['android', 'ios', 'web', 'desktop'], true) ? $platform : 'android';
        $isStorePlatform = in_array($platform, ['android', 'ios'], true);
        $prefix = "{$appType}_{$platform}";
        $minimumBuild = $isStorePlatform
            ? max(1, (int) ($values["{$prefix}_min_build"] ?? 1))
            : 1;

        return [
            'demo_login_enabled' => (bool) ($values['demo_login_enabled'] ?? false),
            'demo_admin_login_enabled' => $appType === 'admin'
                && (bool) ($values['demo_admin_login_enabled'] ?? false),
            'app_type' => $appType,
            'platform' => $platform,
            'maintenance_mode_enabled' => (bool) ($values['maintenance_mode_enabled'] ?? false),
            'maintenance_title' => (string) ($values['maintenance_title'] ?? 'A quick tune-up is underway'),
            'maintenance_message' => (string) ($values['maintenance_message'] ?? 'Atlas is temporarily unavailable. Please try again shortly.'),
            'force_upgrade_enabled' => (bool) ($values['force_upgrade_enabled'] ?? false),
            'minimum_build_number' => $minimumBuild,
            'minimum_version' => $isStorePlatform
                ? (string) ($values["{$prefix}_min_version"] ?? '1.0.0')
                : $platform,
            'update_title' => (string) ($values['upgrade_title'] ?? 'Update Atlas to continue'),
            'update_message' => (string) ($values['upgrade_message'] ?? 'A newer version is required to continue.'),
            'store_url' => $isStorePlatform ? ($values["{$prefix}_store_url"] ?? null) : null,
            'update_required' => (bool) ($values['force_upgrade_enabled'] ?? false)
                && $isStorePlatform
                && $currentBuild > 0
                && $currentBuild < $minimumBuild,
        ];
    }
}
