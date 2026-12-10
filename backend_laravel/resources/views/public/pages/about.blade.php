@php
    $principles = [
        ['title' => 'No software paywalls', 'copy' => 'Gyms should not have to pay ₹2,000 to ₹15,000 per month or give up a cut of membership fees just to track dues, payroll, WhatsApp reminders, and attendance.'],
        ['title' => 'Mobile-first for real owners', 'copy' => 'Running a gym happens on the floor, not behind a reception desktop. That is why Gym Atlas includes a dedicated iOS and Android Admin app alongside the Web CRM.'],
        ['title' => 'Solo-first for members & trainers', 'copy' => 'Lifters can log unlimited routines and meals without joining a gym, and verified trainers can coach personal clients separately from gym-assigned rosters.'],
        ['title' => 'Built for Indian gyms, ready anywhere', 'copy' => 'From INR billing, eSSL/ZKTeco/Hikvision biometric sync, WhatsApp Business reminders, and Indian food macros to global lifting and studio workflows.'],
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'About', 'item' => route('public.about')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="About Gym Atlas by Techybugs"
    page-description="Gym Atlas by Techybugs is built in India for gyms, trainers, and lifters worldwide — delivering a ₹0 Gym CRM, iOS & Android Admin App, Coach App, and Workout Tracker."
    :schemas="[$breadcrumbSchema]"
>
    <section class="atlas-editorial-hero pb-20 pt-32 sm:pb-24 sm:pt-40">
        <div class="public-container-wide grid items-center gap-8 lg:grid-cols-[1.02fr_.98fr]">
            <div class="relative z-10 py-6 lg:py-14">
                <p class="public-eyebrow">About Gym Atlas</p>
                <h1 class="mt-6 max-w-4xl text-4xl font-semibold leading-[.98] tracking-[-.055em] text-white sm:text-6xl lg:text-7xl">A connected operating layer for the gym ecosystem.</h1>
                <p class="mt-7 max-w-2xl text-base leading-8 text-slate-300 sm:text-lg">Built by Techybugs in India for gyms and fitness communities everywhere, Gym Atlas replaces paper registers, scattered Excel sheets, and pricey CRM subscriptions with one ₹0 platform across Web, iOS, and Android.</p>
                <div class="mt-9 flex flex-wrap gap-3">
                    <a href="{{ route('public.free-gym-crm') }}" class="public-button public-button-primary">Explore Free Gym CRM</a>
                    <a href="{{ route('public.compare') }}" class="public-button public-button-ghost-light">Compare vs paid software</a>
                </div>
            </div>
            <div class="atlas-orbit-map" aria-label="The four connected free Atlas apps and CRM">
                <div class="atlas-orbit-core"><img src="{{ asset('images/public-site/brand/atlas-mark-512.png') }}" width="512" height="512" alt="Atlas" class="h-16 w-16 object-contain"></div>
                @foreach ([['Web CRM','₹0 · 12 modules'],['Admin App','iOS & Android'],['Coach App','iOS & Android'],['Member App','Workout & Diet']] as $surface)
                    <div class="atlas-orbit-node"><strong>{{ $surface[0] }}</strong><span>{{ $surface[1] }}</span></div>
                @endforeach
            </div>
        </div>
    </section>

    <section class="public-section bg-white" aria-labelledby="about-mission-heading">
        <div class="public-container-wide grid gap-14 lg:grid-cols-[.82fr_1.18fr]">
            <div class="lg:sticky lg:top-28 lg:self-start">
                <p class="public-kicker">Why we built Atlas</p>
                <h2 id="about-mission-heading" class="mt-5 max-w-xl text-4xl font-semibold leading-[1.03] tracking-[-.05em] text-slate-950 sm:text-5xl">Enterprise gym tools without the monthly software bill.</h2>
                <p class="mt-6 max-w-xl leading-8 text-slate-600">Most gyms in India and around the world still juggle registers, WhatsApp chats, separate biometric software, and standalone workout apps. Gym Atlas puts all four sides on one free system that works out of the box.</p>
            </div>
            <div>
                @foreach ($principles as $principle)
                    <article class="atlas-story-panel grid gap-4 sm:grid-cols-[4rem_1fr]">
                        <span class="atlas-story-index">0{{ $loop->iteration }}</span>
                        <div><h3 class="font-semibold text-slate-950">{{ $principle['title'] }}</h3><p class="mt-3 max-w-2xl leading-8 text-slate-600">{{ $principle['copy'] }}</p></div>
                    </article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="overflow-hidden bg-slate-50 py-16 sm:py-24">
        <div class="public-container-wide">
            <div class="mb-10 grid items-end gap-6 md:grid-cols-2">
                <div><p class="public-kicker">One record, four perspectives</p><h2 class="mt-4 text-4xl font-semibold tracking-[-.05em] text-slate-950 sm:text-5xl">Built for owners, staff, coaches, and lifters.</h2></div>
                <p class="max-w-xl leading-8 text-slate-600 md:justify-self-end">Members see their workouts, meals, and PRs. Coaches see client progress. Owners see collections, dues, payroll, attendance, and leads across Web, iOS, and Android.</p>
            </div>
            <figure class="atlas-editorial-art"><img src="{{ asset('images/public-site/editorial/gym-operations-team.webp') }}" width="1800" height="900" alt="Gym team using Atlas to coordinate member operations" loading="lazy"><figcaption>Every Gym Atlas app and CRM module is available for ₹0, with strict role-based separation between members, verified trainers, staff, and branch owners.</figcaption></figure>
            <div class="atlas-visual-ribbon">
                @foreach ([['product/member/dashboard-720.webp','Member progress dashboard'],['product/trainer/clients-720.webp','Trainer client overview'],['product/member/workouts-720.webp','Member workout plan'],['product/trainer/workout-builder-720.webp','Trainer workout builder']] as $visual)
                    <figure><img src="{{ asset('images/'.$visual[0]) }}" width="720" height="1280" alt="{{ $visual[1] }}" loading="lazy"></figure>
                @endforeach
            </div>
        </div>
    </section>

    <section class="public-section bg-white"><div class="public-container"><x-public.cta-section eyebrow="Get started free" title="Bring your gym, coaching, or training onto Gym Atlas." copy="Onboard a gym at ₹0, compare us against paid software, or browse gyms near you." primary-label="Explore Free Gym CRM" :primary-href="route('public.free-gym-crm')" secondary-label="How Atlas works" :secondary-href="route('public.how-it-works')" /></div></section>
</x-public.layouts.app>
