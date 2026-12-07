<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Http\Controllers\Controller;
use App\Http\Requests\Event\SaveEventRequest;
use App\Http\Resources\EventBookingResource;
use App\Http\Resources\EventResource;
use App\Models\Branch;
use App\Models\Event;
use App\Models\EventBooking;
use App\Models\Gym;
use App\Models\User;
use App\Services\Audit\AuditLogService;
use App\Services\Authorization\ScopeResolver;
use App\Services\Events\EventService;
use App\Services\Qr\BrandedQrCodeService;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

class EventController extends Controller
{
    public function __construct(
        private readonly EventService $events,
        private readonly ScopeResolver $scope,
        private readonly AuditLogService $audit,
        private readonly BrandedQrCodeService $qrCodes,
    ) {}

    public function index(Request $request)
    {
        $gym = $this->scope->resolveGym($request);
        $branch = $this->scope->resolveBranch($request, false);
        $accessibleBranchIds = $this->scope->branchesQuery($request->user())->where('gym_id', $gym->id)->pluck('id');

        $eventQuery = Event::query()
            ->where('gym_id', $gym->id)
            ->where(fn ($scope) => $scope->whereNull('branch_id')->orWhereIn('branch_id', $accessibleBranchIds))
            ->when($branch, fn ($q) => $q->where(fn ($s) => $s->whereNull('branch_id')->orWhere('branch_id', $branch->id)));

        $p = (clone $eventQuery)
            ->with(['gym:id,name', 'branch:id,name', 'host:id,name,avatar'])
            ->withCount(['bookings as reserved_count' => fn ($q) => $q->whereIn('status', ['reserved', 'attended'])])
            ->latest('starts_at')
            ->paginate(30);

        $hosts = User::query()
            ->whereHas('trainerProfile', fn ($query) => $query
                ->where('gym_id', $gym->id)
                ->where('is_active', true)
                ->where('status', 'active'))
            ->orderBy('name')
            ->get(['id', 'name']);

        return $this->successWithMeta(
            EventResource::collection($p->getCollection()),
            [
                'pagination' => [
                    'current_page' => $p->currentPage(),
                    'from' => $p->firstItem(),
                    'last_page' => $p->lastPage(),
                    'path' => $p->path(),
                    'per_page' => $p->perPage(),
                    'to' => $p->lastItem(),
                    'total' => $p->total(),
                ],
                'summary' => [
                    'total' => (clone $eventQuery)->count(),
                    'upcoming' => (clone $eventQuery)->where('status', 'published')->where('starts_at', '>=', now())->count(),
                    'drafts' => (clone $eventQuery)->where('status', 'draft')->count(),
                    'bookings' => EventBooking::query()
                        ->whereIn('event_id', (clone $eventQuery)->select('id'))
                        ->whereIn('status', ['reserved', 'attended'])
                        ->count(),
                ],
                'hosts' => $hosts,
            ],
            'Gym events fetched successfully.',
        );
    }

    public function show(Request $request, Event $event)
    {
        $gym = $this->scope->resolveGym($request);
        $branch = $this->scope->resolveBranch($request, false);
        $this->assertEventAccessible($request, $gym, $branch, $event);

        $event->load(['gym:id,name', 'branch:id,name', 'host:id,name,avatar'])->loadCount([
            'bookings as reserved_count' => fn ($q) => $q->whereIn('status', ['reserved', 'attended']),
            'bookings as confirmed_bookings_count' => fn ($q) => $q->whereIn('status', ['reserved', 'attended']),
            'bookings as waitlisted_bookings_count' => fn ($q) => $q->where('status', 'waitlisted'),
            'bookings as attended_bookings_count' => fn ($q) => $q->where('status', 'attended'),
        ]);

        $publicUrl = $event->public_token ? route('public.events.show', $event->public_token) : null;
        $qrAvailable = $event->public_token
            && $event->status === 'published'
            && in_array($event->booking_audience, ['atlas_members', 'anyone'], true);

        $payload = array_merge(EventResource::make($event)->resolve($request), [
            'public_url' => $publicUrl,
            'qr_svg_url' => $qrAvailable ? url("/api/gym/events/{$event->id}/qr.svg") : null,
            'poster_svg_url' => $qrAvailable ? url("/api/gym/events/{$event->id}/qr.svg?download=1") : null,
            'confirmed_bookings_count' => (int) ($event->confirmed_bookings_count ?? 0),
            'waitlisted_bookings_count' => (int) ($event->waitlisted_bookings_count ?? 0),
            'attended_bookings_count' => (int) ($event->attended_bookings_count ?? 0),
        ]);

        return $this->success($payload, 'Gym event fetched successfully.');
    }

    public function qr(Request $request, Event $event): Response
    {
        $gym = $this->scope->resolveGym($request);
        $branch = $this->scope->resolveBranch($request, false);
        $this->assertEventAccessible($request, $gym, $branch, $event);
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

    public function store(SaveEventRequest $request)
    {
        $gym = $this->scope->resolveGym($request);
        $branch = $this->scope->resolveBranch($request, false);
        $event = $this->events->save($request->user(), [...$request->validated(), 'scope' => 'gym', 'gym_id' => $gym->id, 'branch_id' => $branch?->id]);
        $this->audit->log('gym.event.created', 'create', $request, $event, $gym, $branch, newValues: $event->toArray());

        return $this->success(EventResource::make($event), 'Gym event created.', 201);
    }

    public function update(SaveEventRequest $request, Event $event)
    {
        $gym = $this->scope->resolveGym($request);
        $branch = $this->scope->resolveBranch($request, false);
        $this->assertEventAccessible($request, $gym, $branch, $event);
        $old = $event->toArray();
        $event = $this->events->save($request->user(), $request->safe()->except(['scope', 'gym_id', 'branch_id']), $event);
        $this->audit->log('gym.event.updated', 'update', $request, $event, $gym, $event->branch, oldValues: $old, newValues: $event->toArray());

        return $this->success(EventResource::make($event), 'Gym event updated.');
    }

    public function cancel(Request $request, Event $event)
    {
        $gym = $this->scope->resolveGym($request);
        $branch = $this->scope->resolveBranch($request, false);
        $this->assertEventAccessible($request, $gym, $branch, $event);
        $data = $request->validate(['reason' => ['required', 'string', 'max:500']]);
        $updated = $this->events->cancelEvent($event, $data['reason']);
        $this->audit->log('gym.event.cancelled', 'update', $request, $updated, $gym, $event->branch, newValues: $updated->toArray());

        return $this->success(EventResource::make($updated), 'Event cancelled.');
    }

    public function roster(Request $request, Event $event)
    {
        $gym = $this->scope->resolveGym($request);
        $branch = $this->scope->resolveBranch($request, false);
        $this->assertEventAccessible($request, $gym, $branch, $event);
        $p = $event->bookings()->with('user:id,name,email,phone,avatar')->orderBy('booked_at')->paginate(100);

        return $this->paginated($p, EventBookingResource::collection($p->getCollection()), 'Event roster fetched successfully.');
    }

    public function attendance(Request $request, Event $event, EventBooking $booking)
    {
        $gym = $this->scope->resolveGym($request);
        $branch = $this->scope->resolveBranch($request, false);
        $this->assertEventAccessible($request, $gym, $branch, $event);
        abort_unless($booking->event_id === $event->id, 403);
        $data = $request->validate(['status' => ['required', 'in:attended,no_show']]);
        $updated = $this->events->checkIn($request->user(), $booking, $data['status'] === 'no_show');
        $this->audit->log('gym.event_attendance.updated', 'update', $request, $updated, $gym, $event->branch, newValues: $updated->toArray(), context: ['event_id' => $event->id]);

        return $this->success(EventBookingResource::make($updated), 'Roster attendance updated.');
    }

    private function assertEventAccessible(Request $request, Gym $gym, ?Branch $selectedBranch, Event $event): void
    {
        abort_unless($event->gym_id === $gym->id, 403);
        if ($event->branch_id === null) {
            return;
        }

        abort_unless($this->scope->canAccessBranch($request->user(), $event->branch_id), 403);
        abort_if($selectedBranch && $selectedBranch->id !== $event->branch_id, 403);
    }
}
