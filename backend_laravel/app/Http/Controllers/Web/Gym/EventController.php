<?php

namespace App\Http\Controllers\Web\Gym;

use App\Enums\PermissionName;
use App\Http\Controllers\Controller;
use App\Http\Requests\Event\SaveEventRequest;
use App\Models\Event;
use App\Models\EventBooking;
use App\Models\Gym;
use App\Models\User;
use App\Services\Audit\AuditLogService;
use App\Services\Events\EventService;
use App\Services\Qr\BrandedQrCodeService;
use App\Services\Web\GymWebPanelService;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\View\View;

class EventController extends Controller
{
    public function __construct(
        private readonly EventService $events,
        private readonly GymWebPanelService $panel,
        private readonly AuditLogService $audit,
        private readonly BrandedQrCodeService $qrCodes,
    ) {}

    public function index(Request $request): View
    {
        $gym = $this->panel->resolveGym($request);
        $branch = $this->panel->resolveBranch($request, $gym);
        $this->panel->assertPermission($request, PermissionName::EventsView->value, $gym, $branch?->id);
        $accessibleBranchIds = $this->panel->accessibleBranchIds($request, $gym);

        $eventQuery = Event::query()
            ->where('gym_id', $gym->id)
            ->where(fn ($scope) => $scope->whereNull('branch_id')->orWhereIn('branch_id', $accessibleBranchIds))
            ->when($branch, fn ($query) => $query->where(fn ($scope) => $scope->whereNull('branch_id')->orWhere('branch_id', $branch->id)));

        return view('web.events.index', [
            'pageTitle' => 'Gym Events',
            'breadcrumbs' => ['Gym', 'Events'],
            'panel' => 'gym',
            'gym' => $gym,
            'branch' => $branch,
            'events' => (clone $eventQuery)
                ->with(['host:id,name', 'branch:id,name'])
                ->withCount(['bookings as reserved_count' => fn ($query) => $query->whereIn('status', ['reserved', 'attended'])])
                ->latest('starts_at')
                ->paginate(25),
            'eventSummary' => [
                'total' => (clone $eventQuery)->count(),
                'upcoming' => (clone $eventQuery)->where('status', 'published')->where('starts_at', '>=', now())->count(),
                'drafts' => (clone $eventQuery)->where('status', 'draft')->count(),
                'bookings' => EventBooking::query()->whereIn('event_id', (clone $eventQuery)->select('id'))->whereIn('status', ['reserved', 'attended'])->count(),
            ],
            'hosts' => User::query()->whereHas('trainerProfile', fn ($query) => $query->where('gym_id', $gym->id)->where('is_active', true)->where('status', 'active'))->orderBy('name')->get(['id', 'name']),
            'canManageEvents' => $this->panel->canPermission($request, PermissionName::EventsManage->value, $gym, $branch?->id),
            'canViewRoster' => $this->panel->canPermission($request, PermissionName::EventBookingsView->value, $gym, $branch?->id),
            'canCheckIn' => $this->panel->canPermission($request, PermissionName::EventCheckIn->value, $gym, $branch?->id),
        ]);
    }

    public function store(SaveEventRequest $request): RedirectResponse
    {
        $gym = $this->panel->resolveGym($request);
        $branch = $this->panel->resolveBranch($request, $gym);
        $this->panel->assertPermission($request, PermissionName::EventsManage->value, $gym, $branch?->id);
        $event = $this->events->save($request->user(), [...$request->validated(), 'scope' => 'gym', 'gym_id' => $gym->id, 'branch_id' => $branch?->id]);
        $this->audit->log('gym.event.created', 'create', $request, $event, $gym, $branch, newValues: $event->toArray());

        return back()->with('status', 'Gym event created successfully.');
    }

    public function show(Request $request, Event $event): View
    {
        $gym = $this->panel->resolveGym($request);
        $permissionBranchId = $this->assertEventAccessible($request, $gym, $event);
        $this->panel->assertPermission($request, PermissionName::EventBookingsView->value, $gym, $permissionBranchId);

        $event->load(['host', 'branch'])->loadCount([
            'bookings as confirmed_bookings_count' => fn ($query) => $query->whereIn('status', ['reserved', 'attended']),
            'bookings as waitlisted_bookings_count' => fn ($query) => $query->where('status', 'waitlisted'),
            'bookings as attended_bookings_count' => fn ($query) => $query->where('status', 'attended'),
        ]);

        return view('web.events.show', ['pageTitle' => $event->title, 'breadcrumbs' => ['Gym', 'Events', $event->title], 'panel' => 'gym', 'gym' => $gym, 'event' => $event, 'bookings' => $event->bookings()->with('user')->orderBy('booked_at')->paginate(100), 'canManageEvents' => $this->panel->canPermission($request, PermissionName::EventsManage->value, $gym, $event->branch_id), 'canCheckIn' => $this->panel->canPermission($request, PermissionName::EventCheckIn->value, $gym, $event->branch_id), 'publicEventUrl' => $event->public_token ? route('public.events.show', $event->public_token) : null]);
    }

    public function edit(Request $request, Event $event): View
    {
        $gym = $this->panel->resolveGym($request);
        $permissionBranchId = $this->assertEventAccessible($request, $gym, $event);
        $this->panel->assertPermission($request, PermissionName::EventsManage->value, $gym, $permissionBranchId);
        abort_unless(in_array($event->status, ['draft', 'published'], true), 404);

        return view('web.events.edit', ['pageTitle' => 'Edit '.$event->title, 'breadcrumbs' => ['Gym', 'Events', 'Edit'], 'panel' => 'gym', 'gym' => $gym, 'event' => $event, 'hosts' => User::query()->whereHas('trainerProfile', fn ($q) => $q->where('gym_id', $gym->id)->where('is_active', true)->where('status', 'active'))->orderBy('name')->get(['id', 'name'])]);
    }

    public function update(SaveEventRequest $request, Event $event): RedirectResponse
    {
        $gym = $this->panel->resolveGym($request);
        $permissionBranchId = $this->assertEventAccessible($request, $gym, $event);
        $this->panel->assertPermission($request, PermissionName::EventsManage->value, $gym, $permissionBranchId);
        $old = $event->toArray();
        $event = $this->events->save($request->user(), $request->safe()->except(['scope', 'gym_id', 'branch_id']), $event);
        $this->audit->log('gym.event.updated', 'update', $request, $event, $gym, $event->branch, oldValues: $old, newValues: $event->toArray());

        return redirect()->route('web.gym.events.show', array_merge($request->only(['gym', 'branch']), ['event' => $event]))->with('status', 'Event updated successfully.');
    }

    public function cancel(Request $request, Event $event): RedirectResponse
    {
        $gym = $this->panel->resolveGym($request);
        $permissionBranchId = $this->assertEventAccessible($request, $gym, $event);
        $this->panel->assertPermission($request, PermissionName::EventsManage->value, $gym, $permissionBranchId);
        $data = $request->validate(['reason' => ['required', 'string', 'max:500']]);
        $event = $this->events->cancelEvent($event, $data['reason']);
        $this->audit->log('gym.event.cancelled', 'update', $request, $event, $gym, $event->branch, newValues: $event->toArray());

        return back()->with('status', 'Event cancelled.');
    }

    public function attendance(Request $request, Event $event, EventBooking $booking): RedirectResponse
    {
        $gym = $this->panel->resolveGym($request);
        $permissionBranchId = $this->assertEventAccessible($request, $gym, $event);
        $this->panel->assertPermission($request, PermissionName::EventCheckIn->value, $gym, $permissionBranchId);
        abort_unless($booking->event_id === $event->id, 404);
        $data = $request->validate(['status' => ['required', 'in:attended,no_show']]);
        $booking = $this->events->checkIn($request->user(), $booking, $data['status'] === 'no_show');
        $this->audit->log('gym.event_attendance.updated', 'update', $request, $booking, $gym, $event->branch, newValues: $booking->toArray(), context: ['event_id' => $event->id]);

        return back()->with('status', 'Attendance updated.');
    }

    public function qr(Request $request, Event $event): Response
    {
        $gym = $this->panel->resolveGym($request);
        $permissionBranchId = $this->assertEventAccessible($request, $gym, $event);
        $this->panel->assertPermission($request, PermissionName::EventsManage->value, $gym, $permissionBranchId);
        abort_unless(
            $event->gym_id === $gym->id
                && $event->public_token
                && $event->status === 'published'
                && in_array($event->booking_audience, ['atlas_members', 'anyone'], true),
            404,
        );

        $download = $request->boolean('download');
        $url = route('public.events.show', $event->public_token);
        $svg = $download
            ? $this->qrCodes->poster(
                $url,
                mb_strtoupper($gym->name),
                $event->title,
                $event->starts_at->timezone(config('app.timezone'))->format('D, d M Y · g:i A'),
                footer: ($event->location_name ?: $gym->name).' · Powered by GymAtlas',
            )
            : $this->qrCodes->code($url);

        return response($svg, 200, [
            'Content-Type' => 'image/svg+xml',
            'Content-Disposition' => ($download ? 'attachment' : 'inline').'; filename="gym-atlas-event-'.$event->id.($download ? '-poster' : '').'.svg"',
            'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    private function assertEventAccessible(Request $request, Gym $gym, Event $event): ?int
    {
        abort_unless($event->gym_id === $gym->id, 404);
        $selectedBranch = $this->panel->resolveBranch($request, $gym);
        if ($event->branch_id !== null) {
            abort_unless(in_array($event->branch_id, $this->panel->accessibleBranchIds($request, $gym), true), 404);
            abort_if($selectedBranch && $selectedBranch->id !== $event->branch_id, 404);
        }

        return $event->branch_id ?? $selectedBranch?->id;
    }
}
