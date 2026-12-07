<?php

namespace App\Http\Controllers\Web\Admin;

use App\Http\Controllers\Controller;
use App\Http\Requests\Event\SaveEventRequest;
use App\Models\Event;
use App\Models\EventBooking;
use App\Models\User;
use App\Services\Audit\AuditLogService;
use App\Services\Events\EventService;
use App\Services\Qr\BrandedQrCodeService;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\View\View;

class EventController extends Controller
{
    public function __construct(
        private readonly EventService $events,
        private readonly AuditLogService $audit,
        private readonly BrandedQrCodeService $qrCodes,
    ) {}

    public function index(): View
    {
        $eventQuery = Event::query()->where('scope', 'global');

        return view('web.events.index', [
            'pageTitle' => 'Global Events',
            'breadcrumbs' => ['Platform', 'Events'],
            'panel' => 'admin',
            'events' => (clone $eventQuery)
                ->with(['host:id,name', 'gym:id,name'])
                ->withCount(['bookings as reserved_count' => fn ($q) => $q->whereIn('status', ['reserved', 'attended'])])
                ->latest('starts_at')
                ->paginate(25),
            'eventSummary' => [
                'total' => (clone $eventQuery)->count(),
                'upcoming' => (clone $eventQuery)->where('status', 'published')->where('starts_at', '>=', now())->count(),
                'drafts' => (clone $eventQuery)->where('status', 'draft')->count(),
                'bookings' => EventBooking::query()->whereHas('event', fn ($query) => $query->where('scope', 'global'))->whereIn('status', ['reserved', 'attended'])->count(),
            ],
            'hosts' => User::query()->role('trainer')->where('is_active', true)->orderBy('name')->get(['id', 'name']),
            'canManageEvents' => true,
            'canViewRoster' => true,
            'canCheckIn' => true,
        ]);
    }

    public function store(SaveEventRequest $request): RedirectResponse
    {
        $event = $this->events->save($request->user(), [...$request->validated(), 'scope' => 'global', 'gym_id' => null, 'branch_id' => null]);
        $this->audit->log('platform.event.created', 'create', $request, $event, newValues: $event->toArray());

        return back()->with('status', 'Global event created successfully.');
    }

    public function show(Event $event): View
    {
        abort_unless($event->scope === 'global', 404);

        $event->load(['host', 'gym', 'branch'])->loadCount([
            'bookings as confirmed_bookings_count' => fn ($query) => $query->whereIn('status', ['reserved', 'attended']),
            'bookings as waitlisted_bookings_count' => fn ($query) => $query->where('status', 'waitlisted'),
            'bookings as attended_bookings_count' => fn ($query) => $query->where('status', 'attended'),
        ]);

        return view('web.events.show', ['pageTitle' => $event->title, 'breadcrumbs' => ['Platform', 'Events', $event->title], 'panel' => 'admin', 'event' => $event, 'bookings' => $event->bookings()->with('user')->orderBy('booked_at')->paginate(100), 'canManageEvents' => true, 'canCheckIn' => true, 'publicEventUrl' => $event->public_token ? route('public.events.show', $event->public_token) : null]);
    }

    public function edit(Event $event): View
    {
        abort_unless($event->scope === 'global' && in_array($event->status, ['draft', 'published'], true), 404);

        return view('web.events.edit', ['pageTitle' => 'Edit '.$event->title, 'breadcrumbs' => ['Platform', 'Events', 'Edit'], 'panel' => 'admin', 'event' => $event, 'hosts' => User::query()->role('trainer')->where('is_active', true)->orderBy('name')->get(['id', 'name'])]);
    }

    public function update(SaveEventRequest $request, Event $event): RedirectResponse
    {
        abort_unless($event->scope === 'global', 404);
        $old = $event->toArray();
        $event = $this->events->save($request->user(), $request->safe()->except(['scope', 'gym_id', 'branch_id']), $event);
        $this->audit->log('platform.event.updated', 'update', $request, $event, oldValues: $old, newValues: $event->toArray());

        return redirect()->route('web.admin.events.show', $event)->with('status', 'Event updated successfully.');
    }

    public function cancel(Request $request, Event $event): RedirectResponse
    {
        abort_unless($event->scope === 'global', 404);
        $data = $request->validate(['reason' => ['required', 'string', 'max:500']]);
        $event = $this->events->cancelEvent($event, $data['reason']);
        $this->audit->log('platform.event.cancelled', 'update', $request, $event, newValues: $event->toArray());

        return back()->with('status', 'Event cancelled.');
    }

    public function attendance(Request $request, Event $event, EventBooking $booking): RedirectResponse
    {
        abort_unless($event->scope === 'global' && $booking->event_id === $event->id, 404);
        $data = $request->validate(['status' => ['required', 'in:attended,no_show']]);
        $booking = $this->events->checkIn($request->user(), $booking, $data['status'] === 'no_show');
        $this->audit->log('platform.event_attendance.updated', 'update', $request, $booking, newValues: $booking->toArray(), context: ['event_id' => $event->id]);

        return back()->with('status', 'Attendance updated.');
    }

    public function qr(Request $request, Event $event): Response
    {
        abort_unless(
            $event->scope === 'global'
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
                'ATLAS EVENT',
                $event->title,
                $event->starts_at->timezone(config('app.timezone'))->format('D, d M Y · g:i A'),
                footer: 'Reserve your place · Powered by GymAtlas',
            )
            : $this->qrCodes->code($url);

        return response($svg, 200, [
            'Content-Type' => 'image/svg+xml',
            'Content-Disposition' => ($download ? 'attachment' : 'inline').'; filename="gym-atlas-event-'.$event->id.($download ? '-poster' : '').'.svg"',
            'X-Content-Type-Options' => 'nosniff',
        ]);
    }
}
