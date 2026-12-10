@php
    $footerRoute = static fn (string $route, string $fallback): string => Route::has($route)
        ? route($route)
        : route($fallback);

    $footerGroups = [
        'Product' => [
            ['Free Gym CRM', 'public.free-gym-crm', 'public.for-gyms'],
            ['Gym Admin App (iOS & Android)', 'public.gym-admin-app', 'public.for-gyms'],
            ['Workout Tracker App', 'public.workout-tracker-app', 'public.member-app'],
            ['Member App', 'public.member-app', 'public.gyms.index'],
            ['Trainer App (Coach)', 'public.trainer-app', 'public.for-trainers'],
            ['Gym Management', 'public.gym-management', 'public.for-gyms'],
        ],
        'Explore' => [
            ['Biometric & QR Attendance', 'public.gym-biometric-attendance', 'public.free-gym-crm'],
            ['WhatsApp Automation', 'public.gym-whatsapp-automation', 'public.free-gym-crm'],
            ['Billing & Payroll', 'public.gym-billing-and-payroll', 'public.free-gym-crm'],
            ['Free Calculators (1RM & Macro)', 'public.tools', 'public.pricing'],
            ['Exercise Library', 'public.exercises.index', 'public.workout-tracker-app'],
            ['Workout Books', 'public.workout-books.index', 'public.workout-tracker-app'],
            ['Indian Food Macros', 'public.foods.index', 'public.workout-tracker-app'],
            ['Compare vs Paid CRMs', 'public.compare', 'public.pricing'],
            ['Find Gyms', 'public.gyms.index', 'public.gyms.index'],
        ],
        'Company' => [
            ['Product Overview', 'public.product', 'public.home'],
            ['How Atlas Works', 'public.how-it-works', 'public.home'],
            ['For Gym Owners', 'public.for-gyms', 'public.for-gyms'],
            ['For Trainers', 'public.for-trainers', 'public.for-trainers'],
            ['Pricing (₹0 Forever)', 'public.pricing', 'public.pricing'],
            ['About Gym Atlas', 'public.about', 'public.about'],
            ['Help & FAQ', 'public.faq', 'public.contact'],
            ['Contact', 'public.contact', 'public.contact'],
            ['Gym Login', 'web.gym.login', 'web.gym.login'],
        ],
        'Legal' => [
            ['Privacy Policy', 'public.privacy-policy', 'public.privacy-policy'],
            ['Terms', 'public.terms', 'public.terms'],
            ['Account Deletion', 'public.account-deletion', 'public.account-deletion'],
        ],
    ];
    $whatsappNumber = preg_replace('/\D+/', '', (string) config('services.public_whatsapp.number', '917451008842'));
    $whatsappHref = 'https://wa.me/'.$whatsappNumber.'?text='.urlencode('Hello Atlas, I would like help choosing the right access path.');
@endphp

<footer class="public-footer" aria-labelledby="public-footer-heading">
    <div class="public-footer-glow" aria-hidden="true"></div>
    <div class="public-container-wide public-footer-inner">
        <section class="public-footer-contact-strip" aria-labelledby="public-footer-heading">
            <div class="public-footer-contact-copy">
                <span class="public-footer-eyebrow">₹0 Software Cost · iOS, Android &amp; Web</span>
                <h2 id="public-footer-heading">Moving a gym off registers, or setting up your coaching desk? Talk directly with our team.</h2>
            </div>
            <div class="public-footer-contact-actions">
                <a href="{{ route('public.contact') }}" class="public-button public-button-primary">Send an enquiry</a>
                <a href="{{ $whatsappHref }}" class="public-button public-button-on-dark" target="_blank" rel="noopener noreferrer">WhatsApp</a>
            </div>
        </section>

        <div class="public-footer-main">
            <div class="public-footer-brand-column">
                <a class="public-brand public-brand-footer" href="{{ route('public.home') }}" aria-label="Gym Atlas home">
                    <img
                        class="public-brand-lockup public-brand-lockup-on-dark"
                        src="{{ asset('images/brand/generated/gym-atlas-lockup-on-dark.png') }}"
                        width="220"
                        height="73"
                        loading="lazy"
                        alt="Gym Atlas — Discipline in Motion"
                    >
                </a>
                <p>Free Gym CRM, iOS &amp; Android Gym Admin App, Workout &amp; Diet Tracker, and Personal Trainer Coach App built for India and worldwide.</p>
                <div class="public-footer-audience-links" aria-label="Quick actions">
                    <a href="{{ route('public.workout-tracker-app') }}">I want the workout tracker <span aria-hidden="true">→</span></a>
                    <a href="{{ route('public.for-trainers') }}">I’m a trainer <span aria-hidden="true">→</span></a>
                    <a href="{{ route('public.free-gym-crm') }}">I run a gym <span aria-hidden="true">→</span></a>
                </div>
            </div>

            <nav class="public-footer-navigation" aria-label="Footer navigation">
                @foreach ($footerGroups as $heading => $links)
                    <div class="public-footer-group">
                        <h3>{{ $heading }}</h3>
                        <ul>
                            @foreach ($links as [$label, $route, $fallback])
                                <li><a href="{{ $footerRoute($route, $fallback) }}">{{ $label }}</a></li>
                            @endforeach
                        </ul>
                    </div>
                @endforeach
            </nav>
        </div>

        <div class="public-footer-bottom">
            <p>© {{ date('Y') }} Gym Atlas by Techybugs. All rights reserved.</p>
            <p class="public-footer-status"><span aria-hidden="true"></span>Free CRM + iOS &amp; Android apps for gyms, coaches &amp; lifters</p>
        </div>
    </div>
</footer>
