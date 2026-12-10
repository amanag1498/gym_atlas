@php
    $faqs = [
        [
            'question' => 'Are these Gym Atlas fitness and gym calculators completely free to use?',
            'answer' => 'Yes. You can use the Gym CRM Savings Calculator, 1-Rep Max (1RM) Calculator, and Indian TDEE & Macro Calculator anytime without signing in or paying anything.',
        ],
        [
            'question' => 'How accurate is the 1RM formula used here?',
            'answer' => 'The calculator uses the Epley formula (weight multiplied by 1 plus reps divided by 30), which is the standard strength-training estimate for 1 to 12 rep sets.',
        ],
        [
            'question' => 'How does the Gym CRM Savings Calculator estimate software savings?',
            'answer' => 'It compares what typical Indian gym CRMs charge per branch per month (plus 18% GST) against Gym Atlas at ₹0 software fee and 0% commission on collections.',
        ],
        [
            'question' => 'Can I save my macro targets and 1RM working weights in an app?',
            'answer' => 'Yes. The Gym Atlas Member App on iOS and Android lets you log unlimited workouts, track PRs automatically, and track daily meals using the Indian and global Food Catalog for ₹0.',
        ],
    ];

    $webAppSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'WebApplication',
        'name' => 'Gym Atlas Free Fitness & Gym Calculators',
        'applicationCategory' => 'UtilitiesApplication, HealthApplication',
        'operatingSystem' => 'Web',
        'offers' => ['@type' => 'Offer', 'price' => '0', 'priceCurrency' => 'INR'],
        'description' => 'Free interactive Gym CRM Annual Savings Calculator, 1-Rep Max (1RM) Strength Calculator, and Indian TDEE & Macro Calculator.',
    ];

    $faqSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'FAQPage',
        'mainEntity' => collect($faqs)->map(fn (array $faq): array => [
            '@type' => 'Question',
            'name' => $faq['question'],
            'acceptedAnswer' => ['@type' => 'Answer', 'text' => $faq['answer']],
        ])->all(),
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Free Tools & Calculators', 'item' => route('public.tools')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Free Fitness & Gym Calculators: 1RM, Indian Macro & CRM Savings"
    page-description="Free interactive calculators for India: Gym CRM annual savings calculator (₹0 vs paid CRMs), 1-Rep Max (1RM) lifting table, and Indian TDEE, calorie & protein macro calculator."
    :schemas="[$webAppSchema, $faqSchema, $breadcrumbSchema]"
>
    {{-- Centered Dark Header Band --}}
    <section class="cine-hero-dark">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="cine-pill-tag">Free Calculators · Instant Math · Zero Login</span>
                <h1 class="cine-display">Real numbers for gym owners and lifters — <span class="cine-gradient-word">no sign-up wall.</span></h1>
                <p class="cine-lead">Work out how much your gym saves switching off paid monthly subscriptions, dial in next week’s bench or squat working sets, or estimate daily Indian calories and protein targets right here.</p>
                <div class="cine-actions">
                    <a href="#crm-savings" class="public-button public-button-primary cine-btn-pill">01 · CRM Savings <span aria-hidden="true">→</span></a>
                    <a href="#onerm-calc" class="cine-btn-glass">02 · 1-Rep Max (1RM)</a>
                    <a href="#macro-calc" class="cine-btn-glass">03 · Indian Macros</a>
                </div>
            </div>
        </div>
    </section>

    {{-- 1. Gym CRM Savings Calculator --}}
    <section id="crm-savings" class="ops-section bg-slate-50 scroll-mt-24 border-b border-[#E2E8F0]" aria-labelledby="crm-savings-heading">
        <div class="public-container-wide">
            <div class="max-w-3xl">
                <p class="atlas-section-eyebrow">01 · For gym owners</p>
                <h2 id="crm-savings-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-4xl">Gym CRM Annual Savings Calculator</h2>
                <p class="mt-3 leading-7 text-[#475569]">See what stays inside your business every year when you move from paid monthly CRM software (+ 18% GST) to Gym Atlas at ₹0.</p>
            </div>
            <div class="atlas-calc-shell mt-8">
                <div class="atlas-calc-grid">
                    <div class="atlas-calc-controls">
                        <label class="atlas-calc-field">
                            <span class="atlas-calc-field-head"><span>Number of gym branches</span><output id="calc-branches-out">1 branch</output></span>
                            <input id="calc-branches" class="atlas-calc-range" type="range" min="1" max="15" value="1">
                        </label>
                        <label class="atlas-calc-field">
                            <span class="atlas-calc-field-head"><span>Current monthly CRM fee per branch (₹)</span><output id="calc-fee-out">₹1,500 / mo</output></span>
                            <input id="calc-fee" class="atlas-calc-range" type="range" min="500" max="5000" step="100" value="1500">
                        </label>
                        <label class="atlas-calc-field">
                            <span class="atlas-calc-field-head"><span>Extra monthly biometric / WhatsApp add-on (₹)</span><output id="calc-addon-out">₹500 / mo</output></span>
                            <input id="calc-addon" class="atlas-calc-range" type="range" min="0" max="3000" step="100" value="500">
                        </label>
                        <label class="flex items-center gap-3 text-sm font-semibold text-[#0F172A] cursor-pointer">
                            <input id="calc-gst" type="checkbox" checked class="h-4 w-4 accent-[#465FFF]">
                            <span>Include 18% GST on paid software invoice</span>
                        </label>
                    </div>
                    <div class="atlas-calc-output">
                        <div>
                            <p class="atlas-mobile-preview-kicker">Your annual savings with Gym Atlas</p>
                            <div id="calc-annual-savings" class="atlas-calc-big-number">₹28,320 / yr</div>
                            <p class="mt-2 text-sm text-slate-300">Money staying inside your gym instead of software subscriptions.</p>
                        </div>
                        <div class="atlas-calc-breakdown">
                            <div class="atlas-calc-breakdown-row"><span>3-Year cumulative savings</span><strong id="calc-three-year">₹84,960</strong></div>
                            <div class="atlas-calc-breakdown-row"><span>Gym Atlas software cost</span><strong>₹0 / yr</strong></div>
                            <div class="atlas-calc-breakdown-row"><span>Included apps</span><strong>Web + iOS &amp; Android Admin, Coach, Member</strong></div>
                        </div>
                        <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary justify-center">Switch to Gym Atlas Free</a>
                    </div>
                </div>
            </div>
        </div>
    </section>

    {{-- 2. 1RM Calculator --}}
    <section id="onerm-calc" class="ops-section bg-white scroll-mt-24 border-b border-[#E2E8F0]" aria-labelledby="onerm-heading">
        <div class="public-container-wide">
            <div class="max-w-3xl">
                <p class="atlas-section-eyebrow">02 · For strength lifters</p>
                <h2 id="onerm-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-4xl">1-Rep Max (1RM) &amp; Working Weight Calculator</h2>
                <p class="mt-3 leading-7 text-[#475569]">Enter a clean hard set on bench, squat, deadlift, or overhead press to estimate your true 1RM and percentage working loads.</p>
            </div>
            <div class="atlas-calc-shell mt-8">
                <div class="atlas-calc-grid">
                    <div class="atlas-calc-controls">
                        <div class="grid gap-5 sm:grid-cols-2">
                            <label class="atlas-calc-field">
                                <span class="atlas-calc-field-head"><span>Weight lifted (kg)</span></span>
                                <input id="rm-weight" type="number" min="1" max="500" step="0.5" value="80" class="form-control">
                            </label>
                            <label class="atlas-calc-field">
                                <span class="atlas-calc-field-head"><span>Reps completed (1–15)</span></span>
                                <input id="rm-reps" type="number" min="1" max="15" step="1" value="5" class="form-control">
                            </label>
                        </div>
                        <div class="grid grid-cols-2 gap-3 sm:grid-cols-4" id="rm-pct-grid">
                            <div class="rounded-xl border border-[#E2E8F0] bg-[#F8FAFC] p-3 text-center"><span class="block text-xs font-bold text-[#64748B]">90% (~3–4 reps)</span><strong class="mt-1 block text-lg font-bold text-[#0F172A]" data-rm-pct="0.9">84 kg</strong></div>
                            <div class="rounded-xl border border-[#E2E8F0] bg-[#F8FAFC] p-3 text-center"><span class="block text-xs font-bold text-[#64748B]">85% (~5–6 reps)</span><strong class="mt-1 block text-lg font-bold text-[#0F172A]" data-rm-pct="0.85">79.5 kg</strong></div>
                            <div class="rounded-xl border border-[#E2E8F0] bg-[#F8FAFC] p-3 text-center"><span class="block text-xs font-bold text-[#64748B]">80% (~7–8 reps)</span><strong class="mt-1 block text-lg font-bold text-[#0F172A]" data-rm-pct="0.8">74.5 kg</strong></div>
                            <div class="rounded-xl border border-[#E2E8F0] bg-[#F8FAFC] p-3 text-center"><span class="block text-xs font-bold text-[#64748B]">70% (~10–12 reps)</span><strong class="mt-1 block text-lg font-bold text-[#0F172A]" data-rm-pct="0.7">65.5 kg</strong></div>
                        </div>
                    </div>
                    <div class="atlas-calc-output">
                        <div>
                            <p class="atlas-mobile-preview-kicker">Estimated 1-Rep Max (Epley)</p>
                            <div id="rm-output" class="atlas-calc-big-number">93.5 kg</div>
                            <p class="mt-2 text-sm text-slate-300">Log sets, track Personal Records, and watch your volume climb automatically in Gym Atlas.</p>
                        </div>
                        <a href="{{ route('public.workout-tracker-app') }}" class="public-button public-button-primary justify-center">Track PRs in Free Member App</a>
                    </div>
                </div>
            </div>
        </div>
    </section>

    {{-- 3. Indian TDEE & Macro Calculator --}}
    <section id="macro-calc" class="ops-section bg-slate-50 scroll-mt-24 border-b border-[#E2E8F0]" aria-labelledby="macro-heading">
        <div class="public-container-wide">
            <div class="max-w-3xl">
                <p class="atlas-section-eyebrow">03 · For fat loss &amp; muscle gain</p>
                <h2 id="macro-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-4xl">Indian TDEE, Calorie &amp; Protein Calculator</h2>
                <p class="mt-3 leading-7 text-[#475569]">Estimate your daily maintenance calories, cut or lean-bulk target, and protein/carb/fat grams using everyday Indian protein options.</p>
            </div>
            <div class="atlas-calc-shell mt-8">
                <div class="atlas-calc-grid">
                    <div class="atlas-calc-controls">
                        <div class="grid gap-4 sm:grid-cols-3">
                            <label class="atlas-calc-field"><span class="atlas-calc-field-head"><span>Age</span></span><input id="mac-age" type="number" min="15" max="80" value="26" class="form-control"></label>
                            <label class="atlas-calc-field"><span class="atlas-calc-field-head"><span>Height (cm)</span></span><input id="mac-height" type="number" min="120" max="230" value="174" class="form-control"></label>
                            <label class="atlas-calc-field"><span class="atlas-calc-field-head"><span>Weight (kg)</span></span><input id="mac-weight" type="number" min="35" max="200" value="74" class="form-control"></label>
                        </div>
                        <div class="grid gap-4 sm:grid-cols-3">
                            <label class="atlas-calc-field">
                                <span class="atlas-calc-field-head"><span>Sex</span></span>
                                <select id="mac-sex" class="form-control"><option value="male" selected>Male</option><option value="female">Female</option></select>
                            </label>
                            <label class="atlas-calc-field">
                                <span class="atlas-calc-field-head"><span>Activity</span></span>
                                <select id="mac-activity" class="form-control">
                                    <option value="1.2">Desk job (1.2x)</option>
                                    <option value="1.375">Light 1–3 workouts/wk</option>
                                    <option value="1.55" selected>Moderate 3–5 workouts/wk</option>
                                    <option value="1.725">Heavy 6–7 workouts/wk</option>
                                </select>
                            </label>
                            <label class="atlas-calc-field">
                                <span class="atlas-calc-field-head"><span>Goal</span></span>
                                <select id="mac-goal" class="form-control">
                                    <option value="-450">Fat loss (-450 kcal)</option>
                                    <option value="0" selected>Maintain weight</option>
                                    <option value="300">Lean muscle gain (+300 kcal)</option>
                                </select>
                            </label>
                        </div>
                    </div>
                    <div class="atlas-calc-output">
                        <div>
                            <p class="atlas-mobile-preview-kicker">Daily calorie &amp; macro target</p>
                            <div id="mac-calories" class="atlas-calc-big-number">2,650 kcal</div>
                            <p id="mac-tdee-note" class="mt-2 text-sm text-slate-300">Estimated maintenance TDEE: 2,650 kcal / day</p>
                        </div>
                        <div class="atlas-calc-breakdown">
                            <div class="atlas-calc-breakdown-row"><span>Protein target</span><strong id="mac-protein">148 g / day</strong></div>
                            <div class="atlas-calc-breakdown-row"><span>Carbohydrates</span><strong id="mac-carbs">345 g / day</strong></div>
                            <div class="atlas-calc-breakdown-row"><span>Fats</span><strong id="mac-fats">74 g / day</strong></div>
                            <div class="atlas-calc-breakdown-row"><span>Indian food protein ideas</span><strong id="mac-indian">Paneer, eggs, dal, curd, chicken, whey</strong></div>
                        </div>
                        <a href="{{ route('public.workout-tracker-app') }}" class="public-button public-button-primary justify-center">Track Meals in Free Member App</a>
                    </div>
                </div>
            </div>
        </div>
    </section>

    <section class="ops-section bg-white" aria-labelledby="tools-faq-heading">
        <div class="public-container">
            <div class="public-section-heading">
                <p class="atlas-section-eyebrow">Calculator FAQ</p>
                <h2 id="tools-faq-heading" class="mt-2">Quick answers about these numbers.</h2>
            </div>
            <div class="atlas-faq-ledger mt-10 rounded-[1.25rem] px-5 sm:px-8">
                @foreach ($faqs as $faq)
                    <details>
                        <summary><span>{{ $faq['question'] }}</span></summary>
                        <p class="atlas-faq-answer">{{ $faq['answer'] }}</p>
                    </details>
                @endforeach
            </div>
        </div>
    </section>

    <script>
        document.addEventListener('DOMContentLoaded', function () {
            const fmtInr = (n) => '₹' + Math.round(n).toLocaleString('en-IN');

            // 1. CRM Savings Calculator
            const branches = document.getElementById('calc-branches');
            const fee = document.getElementById('calc-fee');
            const addon = document.getElementById('calc-addon');
            const gst = document.getElementById('calc-gst');
            const updateCrm = () => {
                if (!branches || !fee || !addon || !gst) return;
                const b = Number(branches.value || 1);
                const f = Number(fee.value || 0);
                const a = Number(addon.value || 0);
                const mult = gst.checked ? 1.18 : 1;
                const annual = (f + a) * b * 12 * mult;
                document.getElementById('calc-branches-out').textContent = b + (b === 1 ? ' branch' : ' branches');
                document.getElementById('calc-fee-out').textContent = fmtInr(f) + ' / mo';
                document.getElementById('calc-addon-out').textContent = fmtInr(a) + ' / mo';
                document.getElementById('calc-annual-savings').textContent = fmtInr(annual) + ' / yr';
                document.getElementById('calc-three-year').textContent = fmtInr(annual * 3);
            };
            [branches, fee, addon, gst].forEach((el) => el && el.addEventListener('input', updateCrm));
            if (gst) gst.addEventListener('change', updateCrm);
            updateCrm();

            // 2. 1RM Calculator
            const rmW = document.getElementById('rm-weight');
            const rmR = document.getElementById('rm-reps');
            const updateRm = () => {
                if (!rmW || !rmR) return;
                const w = Math.max(1, Number(rmW.value || 0));
                const r = Math.min(15, Math.max(1, Number(rmR.value || 1)));
                const oneRm = r === 1 ? w : w * (1 + r / 30);
                const roundHalf = (val) => Math.round(val * 2) / 2;
                document.getElementById('rm-output').textContent = roundHalf(oneRm) + ' kg';
                document.querySelectorAll('[data-rm-pct]').forEach((el) => {
                    const pct = Number(el.getAttribute('data-rm-pct'));
                    el.textContent = roundHalf(oneRm * pct) + ' kg';
                });
            };
            [rmW, rmR].forEach((el) => el && el.addEventListener('input', updateRm));
            updateRm();

            // 3. Macro Calculator (Mifflin-St Jeor)
            const macIds = ['mac-age', 'mac-height', 'mac-weight', 'mac-sex', 'mac-activity', 'mac-goal'];
            const updateMacros = () => {
                const age = Math.max(15, Number(document.getElementById('mac-age')?.value || 25));
                const ht = Math.max(120, Number(document.getElementById('mac-height')?.value || 170));
                const wt = Math.max(35, Number(document.getElementById('mac-weight')?.value || 70));
                const sex = document.getElementById('mac-sex')?.value || 'male';
                const act = Number(document.getElementById('mac-activity')?.value || 1.55);
                const goal = Number(document.getElementById('mac-goal')?.value || 0);
                const bmr = (10 * wt) + (6.25 * ht) - (5 * age) + (sex === 'male' ? 5 : -161);
                const tdee = Math.round(bmr * act);
                const target = Math.max(1200, tdee + goal);
                const protein = Math.round(wt * 2.0);
                const fats = Math.round((target * 0.25) / 9);
                const carbs = Math.max(50, Math.round((target - (protein * 4) - (fats * 9)) / 4));
                document.getElementById('mac-calories').textContent = target.toLocaleString('en-IN') + ' kcal';
                document.getElementById('mac-tdee-note').textContent = 'Estimated maintenance TDEE: ' + tdee.toLocaleString('en-IN') + ' kcal / day';
                document.getElementById('mac-protein').textContent = protein + ' g / day';
                document.getElementById('mac-carbs').textContent = carbs + ' g / day';
                document.getElementById('mac-fats').textContent = fats + ' g / day';
            };
            macIds.forEach((id) => {
                const el = document.getElementById(id);
                if (el) el.addEventListener('input', updateMacros);
                if (el) el.addEventListener('change', updateMacros);
            });
            updateMacros();
        });
    </script>
</x-public.layouts.app>
