<?php

namespace App\Http\Controllers\Api\Public;

use App\Http\Controllers\Controller;
use App\Http\Requests\Auth\FirebaseLoginRequest;
use App\Http\Requests\Auth\GoogleLoginRequest;
use App\Http\Requests\User\SwitchActiveRoleRequest;
use App\Http\Resources\Auth\AuthSessionResource;
use App\Http\Resources\User\UserResource;
use App\Models\User;
use App\Services\Auth\FirebaseAuthService;
use App\Services\Auth\GoogleAuthService;
use App\Services\Authorization\ActiveRoleManager;
use App\Services\Privacy\ConsentService;
use Illuminate\Http\Request;

class AuthController extends Controller
{
    private const AUTH_USER_RELATIONS = [
        'roles',
        'permissions',
        'gyms.branches',
        'branches',
        'staffAssignments.gym',
        'staffAssignments.branch',
    ];

    public function __construct(
        private readonly GoogleAuthService $googleAuthService,
        private readonly FirebaseAuthService $firebaseAuthService,
        private readonly ActiveRoleManager $activeRoleManager,
        private readonly ConsentService $consentService,
    ) {}

    public function googleLogin(GoogleLoginRequest $request)
    {
        $session = $this->googleAuthService->authenticate(
            idToken: $request->validated('id_token'),
            deviceName: $request->validated('device_name', 'flutter-app'),
        );
        $session['user']->loadMissing(self::AUTH_USER_RELATIONS);

        return $this->success(
            AuthSessionResource::make($session),
            'Google login successful.',
        );
    }

    public function firebaseLogin(FirebaseLoginRequest $request)
    {
        $session = $this->firebaseAuthService->authenticate(
            idToken: $request->validated('id_token'),
            deviceName: $request->validated('device_name', 'flutter-app'),
            appType: $request->validated('app_type'),
        );

        if ($request->boolean('accepted_terms')) {
            $this->consentService->recordLoginAcceptance(
                $session['user'],
                $request,
                $request->boolean('enable_optional_features', true),
            );
        }

        $session['user']->loadMissing(self::AUTH_USER_RELATIONS);

        return $this->success(
            AuthSessionResource::make($session),
            'Firebase login successful.',
        );
    }

    public function me(Request $request)
    {
        return $this->success(UserResource::make($request->user()->load(self::AUTH_USER_RELATIONS)));
    }

    public function logout(Request $request)
    {
        $request->user()->currentAccessToken()?->delete();

        return $this->success(null, 'Logged out successfully.');
    }

    public function switchActiveRole(SwitchActiveRoleRequest $request)
    {
        /** @var User $user */
        $user = $request->user();
        $this->authorize('updateActiveRole', $user);

        $user = $this->activeRoleManager->setActiveRole(
            $user,
            $request->validated('active_role'),
        );

        return $this->success(
            UserResource::make($user->fresh(self::AUTH_USER_RELATIONS)),
            'Active role updated successfully.',
        );
    }
}
