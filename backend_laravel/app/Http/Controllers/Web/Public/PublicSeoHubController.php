<?php

namespace App\Http\Controllers\Web\Public;

use App\Http\Controllers\Controller;
use App\Models\Exercise;
use App\Models\FoodCatalogItem;
use App\Models\Gym;
use App\Models\WorkoutBook;
use App\Services\Discovery\GymDiscoveryService;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;
use Illuminate\View\View;

class PublicSeoHubController extends Controller
{
    /**
     * Curated top 16 Indian gym markets for dedicated city CRM pages.
     *
     * @return array<string, array{slug: string, name: string, state: string, areas: string, local_angle: string}>
     */
    public static function indianCities(): array
    {
        return [
            'mumbai' => [
                'slug' => 'mumbai',
                'name' => 'Mumbai',
                'state' => 'Maharashtra',
                'areas' => 'Andheri, Bandra, Powai, Dadar, Thane, Navi Mumbai, Borivali & Lower Parel',
                'local_angle' => 'High rent and packed morning/evening floor rushes make missed renewals and manual biometric exports costly for Mumbai gyms.',
            ],
            'delhi' => [
                'slug' => 'delhi',
                'name' => 'Delhi',
                'state' => 'Delhi NCR',
                'areas' => 'South Delhi, Rajouri Garden, Rohini, Dwarka, Pitampura, Lajpat Nagar & Preet Vihar',
                'local_angle' => 'Delhi strength clubs, CrossFit boxes, and multi-floor gyms use eSSL/ZKTeco terminals and WhatsApp reminders to keep renewals steady.',
            ],
            'bengaluru' => [
                'slug' => 'bengaluru',
                'name' => 'Bengaluru',
                'state' => 'Karnataka',
                'areas' => 'Indiranagar, Koramangala, HSR Layout, Whitefield, Jayanagar, JP Nagar & Malleshwaram',
                'local_angle' => 'Studio owners and strength clubs across Bengaluru want QR check-ins, mobile Owner Admin access, and trainer commission tracking without paying ₹2,500+/month.',
            ],
            'hyderabad' => [
                'slug' => 'hyderabad',
                'name' => 'Hyderabad',
                'state' => 'Telangana',
                'areas' => 'Jubilee Hills, Banjara Hills, Madhapur, Gachibowli, Kondapur, Kukatpally & Secunderabad',
                'local_angle' => 'Fast-growing multi-branch gyms in Hyderabad need centralized dues, PDF receipts, and staff payroll across every neighborhood branch.',
            ],
            'pune' => [
                'slug' => 'pune',
                'name' => 'Pune',
                'state' => 'Maharashtra',
                'areas' => 'Kothrud, Baner, Wakad, Viman Nagar, Koregaon Park, Hadapsar & Pimpri-Chinchwad',
                'local_angle' => 'Student and IT-corridor gyms in Pune see seasonal membership surges—making Self-Enrollment QR posters and part-payment dues tracking essential.',
            ],
            'chennai' => [
                'slug' => 'chennai',
                'name' => 'Chennai',
                'state' => 'Tamil Nadu',
                'areas' => 'Anna Nagar, Adyar, Velachery, T. Nagar, OMR, Besant Nagar & Porur',
                'local_angle' => 'Neighborhood gyms and coaching studios in Chennai save ₹20,000+ a year moving off paid software and paper registers onto ₹0 Gym Atlas.',
            ],
            'kolkata' => [
                'slug' => 'kolkata',
                'name' => 'Kolkata',
                'state' => 'West Bengal',
                'areas' => 'Salt Lake, New Town, Park Street, Ballygunge, Behala, Dum Dum & Howrah',
                'local_angle' => 'Multi-floor fitness centers across Kolkata replace manual Excel sheets with automated dues tracking, PDF receipts, and mobile Admin access.',
            ],
            'ahmedabad' => [
                'slug' => 'ahmedabad',
                'name' => 'Ahmedabad',
                'state' => 'Gujarat',
                'areas' => 'SG Highway, Satellite, Prahlad Nagar, Navrangpura, Bopal, Bodakdev & Maninagar',
                'local_angle' => 'Fitness clubs and yoga studios in Ahmedabad rely on official Meta WhatsApp reminders, reward streaks, and public trial leads.',
            ],
            'jaipur' => [
                'slug' => 'jaipur',
                'name' => 'Jaipur',
                'state' => 'Rajasthan',
                'areas' => 'Malviya Nagar, Vaishali Nagar, C-Scheme, Mansarovar, Raja Park & Tonk Road',
                'local_angle' => 'Growing gym chains in Jaipur get enterprise biometric sync, trainer commissions, and a free public listing without recurring subscription bills.',
            ],
            'surat' => [
                'slug' => 'surat',
                'name' => 'Surat',
                'state' => 'Gujarat',
                'areas' => 'Vesu, Adajan, Piplod, City Light, Katargam & Varachha',
                'local_angle' => 'Surat gyms use Self-Enrollment QR posters, Hindi/English-friendly WhatsApp onboarding, and mobile QR check-ins at zero software cost.',
            ],
            'lucknow' => [
                'slug' => 'lucknow',
                'name' => 'Lucknow',
                'state' => 'Uttar Pradesh',
                'areas' => 'Gomti Nagar, Hazratganj, Aliganj, Indira Nagar, Mahanagar & Alambagh',
                'local_angle' => 'Gym owners in Lucknow move directly off paper registers using bulk CSV import, instant PDF invoices, and eSSL biometric support.',
            ],
            'chandigarh' => [
                'slug' => 'chandigarh',
                'name' => 'Chandigarh',
                'state' => 'Chandigarh & Tricity',
                'areas' => 'Sector 17, Sector 34, Sector 8, Mohali, Panchkula & Zirakpur',
                'local_angle' => 'Strength clubs and personal training gyms across the Chandigarh Tricity track trainer splits, PR logs, and multi-branch dues in one place.',
            ],
            'indore' => [
                'slug' => 'indore',
                'name' => 'Indore',
                'state' => 'Madhya Pradesh',
                'areas' => 'Vijay Nagar, Palasia, Bhawarkua, Rajendra Nagar, Geeta Bhawan & Bypass Road',
                'local_angle' => 'Indore fitness centers keep 100% of collections with 0% software commission and full mobile access on iOS and Android.',
            ],
            'noida' => [
                'slug' => 'noida',
                'name' => 'Noida',
                'state' => 'Uttar Pradesh (NCR)',
                'areas' => 'Sector 18, Sector 62, Sector 75, Sector 137, Greater Noida & Noida Extension',
                'local_angle' => 'High-volume gyms across Noida and Greater Noida manage corporate trials, biometric turnstiles, and member retention streaks at ₹0.',
            ],
            'gurgaon' => [
                'slug' => 'gurgaon',
                'name' => 'Gurgaon',
                'state' => 'Haryana (NCR)',
                'areas' => 'DLF Phase 1–5, CyberHub, Sohna Road, Golf Course Road, Sector 29 & Sushant Lok',
                'local_angle' => 'Boutique studios, CrossFit boxes, and multi-branch clubs in Gurgaon track trainer commissions, public events, and WhatsApp follow-ups seamlessly.',
            ],
            'kochi' => [
                'slug' => 'kochi',
                'name' => 'Kochi',
                'state' => 'Kerala',
                'areas' => 'Edappally, Kakkanad, Kaloor, MG Road, Vyttila, Panampilly Nagar & Aluva',
                'local_angle' => 'Fitness centers and martial arts studios in Kochi connect biometrics, trainer coaching plans, and member progress tracking under one ₹0 platform.',
            ],
        ];
    }

    /**
     * Factual competitor & migration alternative guides.
     *
     * @return array<string, array<string, mixed>>
     */
    public static function alternatives(): array
    {
        return [
            'excel-and-registers' => [
                'slug' => 'excel-and-registers',
                'eyebrow' => 'Switch from paper & spreadsheets',
                'title' => 'Move Your Gym Off Excel & Paper Registers in 10 Minutes (₹0)',
                'h1' => 'Stop losing renewals inside paper registers and Excel sheets.',
                'description' => 'Migrate your gym from Excel or notebooks to Gym Atlas in minutes for ₹0 using CSV bulk import and printable Self-Enrollment QR posters.',
                'intro' => 'Registers and spreadsheets feel free until part-payments are forgotten, expired members keep walking in, and month-end trainer commissions take half a Sunday to calculate. Gym Atlas stays ₹0 while organizing everything automatically.',
                'other_label' => 'Registers & Excel Sheets',
                'pain_points' => [
                    ['Buried expiry dates', 'Scanning handwritten pages misses expiring quarterly plans until weeks after they end.'],
                    ['Forgotten part-payments', 'Tracking ₹2,000 split balances across notebooks or sticky notes leads to lost revenue every month.'],
                    ['Slow walk-in onboarding', 'Typing every member address, DOB, and emergency phone number by hand creates queues at reception.'],
                    ['Zero mobile visibility', 'Owners away from the front desk have to call staff on WhatsApp just to ask how much cash was collected today.'],
                ],
                'comparison_rows' => [
                    ['Software fee', '₹0 forever (0% cut)', 'Free, but costs hours of manual work'],
                    ['Member onboarding', 'CSV bulk import + Self-Enrollment QR poster', 'Manual typing or handwriting'],
                    ['Pending dues & receipts', 'Automatic overdue list + instant PDF receipts', 'Manual notebook checks'],
                    ['Biometric & QR check-ins', 'eSSL, ZKTeco, Hikvision & mobile QR scan', 'Separate software or paper sign-in'],
                    ['WhatsApp renewal alerts', 'Official Meta signup + renewal reminders', 'Copy-pasting messages one by one'],
                    ['Owner mobile visibility', 'Live iOS & Android Gym Atlas Admin app', 'Call reception for daily totals'],
                ],
                'migration_steps' => [
                    ['Export your current Excel/Google Sheet as CSV', 'Upload your active member roster in minutes inside Gym Atlas Web CRM.'],
                    ['Print your Self-Enrollment QR poster', 'Tape the QR poster at reception so walk-in and renewing members fill in their own details.'],
                    ['Log in on iOS or Android Gym Atlas Admin', 'Check daily collections, approve new signups, and scan member QRs from your phone.'],
                ],
                'honest_note' => 'You do not need biometric hardware or a Meta Cloud API setup on day one. Most gyms start with CSV import, PDF receipts, and mobile QR check-ins in 10 minutes, then connect biometrics or WhatsApp later.',
                'faqs' => [
                    ['question' => 'Can I import my existing Excel member list into Gym Atlas?', 'answer' => 'Yes. Export your Excel or Google Sheet as a CSV file and use bulk CSV import inside Gym Atlas to load your member profiles quickly.'],
                    ['question' => 'Is there really ₹0 fee when moving off Excel?', 'answer' => 'Yes. Gym Atlas charges ₹0 software fee and 0% commission on collections across Web, iOS, and Android.'],
                    ['question' => 'How do walk-in members join without reception typing everything?', 'answer' => 'Print your Self-Enrollment QR poster from Gym Atlas. Walk-ins scan it on their phone, submit their details and chosen plan, and staff approve them in two taps.'],
                    ['question' => 'What if my staff are used to simple workflows?', 'answer' => 'Reception staff can use the Gym Atlas Admin app on iOS or Android to scan QRs, record cash or UPI fees, and share PDF receipts in seconds.'],
                ],
            ],
            'paid-indian-gym-crms' => [
                'slug' => 'paid-indian-gym-crms',
                'eyebrow' => 'Free Gym CRM Alternative in India',
                'title' => 'Free Alternative to Paid Indian Gym CRMs (Okfit, MyGymDesk, Gymowl)',
                'h1' => 'Why pay ₹18,000–₹36,000 a year when Gym Atlas includes more for ₹0?',
                'description' => 'Compare Gym Atlas (₹0, 0% cut) against typical paid gym CRMs in India including Okfit, MyGymDesk, Gymowl, and Torzil—covering iOS/Android Admin apps, biometrics, WhatsApp, and payroll.',
                'intro' => 'Paid Indian gym CRMs typically charge ₹500 to ₹3,000+ per month (+ 18% GST), charge extra per branch, gate eSSL/ZKTeco biometrics behind higher plans, or take a ~1.5% cut on collections. Gym Atlas gives gyms all 12 modules plus native iOS and Android apps for ₹0.',
                'other_label' => 'Typical Paid Indian CRMs',
                'pain_points' => [
                    ['Annual lock-ins & 18% GST', 'Many Indian CRMs require ₹15,000–₹25,000+ upfront annual contracts before you even test multi-branch staff workflows.'],
                    ['Biometrics locked behind high tiers', 'Connecting an existing eSSL or ZKTeco wall terminal often forces an upgrade to ₹2,000+/month plans.'],
                    ['Collection cuts on "free" tiers', 'Some free-to-start gym software takes ~1.5% of every membership payment you process.'],
                    ['Web-only owner experience', 'Many CRMs lack a full native iOS and Android Admin app for owners to track 30-day trends, payroll, and QR check-ins on mobile.'],
                ],
                'comparison_rows' => [
                    ['Annual software price', '₹0 (Web + iOS + Android)', '₹6,000 – ₹36,000+/year + 18% GST'],
                    ['Fee collection commission', '0% on cash, UPI, or card', '0% on paid plans, or ~1.5% on "free" tiers'],
                    ['Native Owner Admin App', 'Included free on iOS & Android', 'Often web-only or extra cost'],
                    ['eSSL, ZKTeco & Hikvision biometrics', 'Included free out of the box', 'Locked behind ₹2,000+/mo plans'],
                    ['Staff salaries & trainer commissions', 'Built-in monthly payroll statements', 'Missing in starter plans'],
                    ['Member rewards, streaks & events', 'Built-in points, leaderboards & QR events', 'Rarely included'],
                ],
                'migration_steps' => [
                    ['Export active members from your old CRM', 'Download your member CSV from your current provider so zero history is lost.'],
                    ['Import into Gym Atlas & configure plans', 'Set up your branches, membership plans, and trainer commission rules in minutes.'],
                    ['Switch reception & members smoothly', 'Start scanning QR or reconnect your eSSL/ZKTeco/Hikvision device with zero software bill next month.'],
                ],
                'honest_note' => 'If your business specifically requires built-in in-app member UPI AutoPay checkout or automated GST tax-splitting invoices directly inside the software today, check those requirements before migrating.',
                'faqs' => [
                    ['question' => 'Is Gym Atlas a limited "free trial" compared to Okfit or MyGymDesk?', 'answer' => 'No. Gym Atlas has no 7-day trial expiry and no member count paywall. The Web CRM and iOS/Android Admin, Coach, and Member apps are ₹0 permanently.'],
                    ['question' => 'Does Gym Atlas take any percentage cut on collections?', 'answer' => 'No. Gym Atlas takes 0% of your gym fee collections.'],
                    ['question' => 'Can I bring my existing eSSL or ZKTeco biometric machine?', 'answer' => 'Yes. Gym Atlas supports eSSL (eBioServer New, ADMS, ePushServer, LAN), ZKTeco (PUSH/ADMS), and Hikvision (ISAPI) for ₹0.'],
                    ['question' => 'Do my members and trainers also get free mobile apps?', 'answer' => 'Yes. Gym Atlas Member and Gym Atlas Coach both run free on iOS and Android alongside the Gym Atlas Admin app.'],
                ],
            ],
            'paid-workout-trackers' => [
                'slug' => 'paid-workout-trackers',
                'eyebrow' => 'Free Workout Tracker Alternative',
                'title' => 'Free Alternative to Routine-Capped Workout Trackers (Hevy, Strong, JEFIT)',
                'h1' => 'Unlimited workout routines, PR graphs, PDF exports, and Indian meal macros for ₹0.',
                'description' => 'Compare Gym Atlas Member App (₹0 on iOS & Android) against routine-capped workout trackers like Hevy and Strong—no 3-routine limits, plus Workout Books and Food Catalog macros.',
                'intro' => 'Popular workout apps give you a great set timer—then hit you with a monthly paywall the moment you try saving a 4th or 5th workout routine, viewing full analytics, or tracking Indian food calories in another app.',
                'other_label' => 'Routine-Capped Workout Apps',
                'pain_points' => [
                    ['3- or 4-routine free limits', 'Trying to keep Push/Pull/Legs, Upper/Lower, and travel bodyweight routines forces a paid subscription on most apps.'],
                    ['Locked analytics & exports', 'Full volume history, multi-month PR curves, and clean routine exports are often paywalled behind Pro tiers.'],
                    ['No Indian diet tracking together', 'You end up installing a second paid calorie app just to log paneer, dal, roti, eggs, and whey macros.'],
                    ['Disconnected from your real gym', 'Standalone logbooks cannot show your gym attendance streak, trainer plans, or membership receipts if you join a gym.'],
                ],
                'comparison_rows' => [
                    ['Price on iOS & Android', '₹0 forever', 'Free capped tier, or ₹300–₹800/mo Pro'],
                    ['Custom workout routine limit', 'Unlimited personal & assigned routines', '3–4 custom routine cap on free plans'],
                    ['Curated Workout Books', 'Included free', 'Paid or limited free programs'],
                    ['PRs & volume trends', 'Included free', 'Full history gated behind Pro'],
                    ['Share routine as PDF or web link', 'Included free', 'Plain text or Pro-only export'],
                    ['Indian & global Food Catalog', 'Built right into the same app', 'Requires a separate diet app'],
                ],
                'migration_steps' => [
                    ['Pick a Workout Book or build your split', 'Recreate your Push/Pull/Legs, Upper/Lower, or 5-day split using our Exercise Catalog in two minutes.'],
                    ['Add your daily meal template', 'Log breakfast, pre-workout, lunch, and dinner macros from the Indian and global Food Catalog.'],
                    ['Train solo or link your gym anytime', 'Keep every PR forever—even if you switch gyms or train at home.'],
                ],
                'honest_note' => 'Gym Atlas focuses on clean personal tracking, Workout Books, PDF/link sharing, and optional gym/coach sync rather than social-network follower feeds or AI-generated workouts.',
                'faqs' => [
                    ['question' => 'Do I need a Gym Atlas gym membership to use the Workout Tracker?', 'answer' => 'No. The Member App works 100% independently on iOS and Android without belonging to any gym.'],
                    ['question' => 'Is there any limit on custom workout routines or logs?', 'answer' => 'No. Save unlimited custom routines, browse Workout Books, and log unlimited sessions for ₹0.'],
                    ['question' => 'Can I share my workout routine with a friend?', 'answer' => 'Yes. Export any workout plan as a PDF or generate a public share link that friends can preview in a browser and copy into their own app.'],
                    ['question' => 'Does it include Indian foods for macro tracking?', 'answer' => 'Yes. The built-in Food Catalog includes Indian and everyday meals with calories, protein, carbs, fats, and fiber.'],
                ],
            ],
            'paid-personal-trainer-apps' => [
                'slug' => 'paid-personal-trainer-apps',
                'eyebrow' => 'Free Personal Trainer App Alternative',
                'title' => 'Free Alternative to Paid Personal Trainer Software (Trainerize, Everfit, TrueCoach)',
                'h1' => 'Coach unlimited clients with reusable templates and zero per-client subscription fees.',
                'description' => 'Compare Gym Atlas Coach (₹0 on iOS & Android) against paid personal trainer software like Trainerize, Everfit, and TrueCoach—supporting gym-assigned and verified independent clients.',
                'intro' => 'Personal training software like Trainerize, Everfit, and TrueCoach charge $20 to $250+ every month as your client roster grows—eating straight into your coaching income. Gym Atlas Coach gives verified independent trainers and gym coaches full programming, nutrition, follow-ups, and chat for ₹0.',
                'other_label' => 'Paid Coaching Software',
                'pain_points' => [
                    ['Monthly per-client pricing tiers', 'Crossing 5, 20, or 50 clients pushes coaches onto expensive USD monthly subscriptions.'],
                    ['Mixing gym vs private clients', 'Trainers working at a gym while coaching private clients struggle to keep the two client lists cleanly separated.'],
                    ['Slow manual program rewrites', 'Without reusable workout and diet templates, assigning programs to new clients wastes hours every week.'],
                    ['Disconnected WhatsApp follow-ups', 'Client notes, check-ins, and chat scatter across personal phone threads instead of sitting beside their training logbook.'],
                ],
                'comparison_rows' => [
                    ['Software fee on iOS & Android', '₹0 forever', '$20 – $250/month per coach'],
                    ['Workout & diet template builders', 'Included free', 'Core paid tier features'],
                    ['Client logs, attendance & progress', 'Full view per client', 'Included on paid plans'],
                    ['Gym + personal client separation', 'Strictly separate scopes in one app', 'Usually one mixed workspace'],
                    ['Private notes, tasks & trial leads', 'Built into daily queue', 'Varies by plan tier'],
                    ['Direct client chat & alerts', 'Included free', 'Included on paid plans'],
                ],
                'migration_steps' => [
                    ['Create your trainer account & verify', 'Submit your profile and certification details for verification if coaching private clients independently.'],
                    ['Build your reusable workout & diet templates', 'Save your go-to fat-loss, strength, and hypertrophy templates once and assign them to new clients in seconds.'],
                    ['Invite clients & coach in one inbox', 'Keep client messages, private notes, workout logs, and body measurements organized in Gym Atlas Coach.'],
                ],
                'honest_note' => 'Gym Atlas Coach is a private workspace for your gym-assigned or verified personal clients—not a public hiring marketplace, live video calling tool, or AI plan generator.',
                'faqs' => [
                    ['question' => 'Is Gym Atlas Coach really ₹0 per month for trainers?', 'answer' => 'Yes. Gym Atlas Coach runs on iOS and Android for ₹0 with no per-client monthly fee.'],
                    ['question' => 'Can I coach both gym members and my own private clients in one app?', 'answer' => 'Yes. Once your account passes verification, you can invite and coach personal clients in a separate scope that never mixes with your gym-assigned roster.'],
                    ['question' => 'Why does independent trainer access require verification?', 'answer' => 'Verification keeps member safety high before a trainer can invite personal clients and assign workout or diet plans independently.'],
                    ['question' => 'Can I reuse workout and diet templates across clients?', 'answer' => 'Yes. Build reusable workout and meal-based diet templates, contribute custom exercises, and assign plans cleanly to eligible clients.'],
                ],
            ],
        ];
    }

    public function exercisesIndex(Request $request): View
    {
        $search = trim((string) $request->string('search'));
        $muscle = trim((string) $request->string('muscle'));
        $equipment = trim((string) $request->string('equipment'));
        $difficulty = trim((string) $request->string('difficulty'));

        if (! Schema::hasTable('exercises')) {
            return view('public.exercises.index', [
                'exercises' => collect(),
                'muscles' => collect(),
                'equipments' => collect(),
                'difficulties' => collect(),
                'filters' => compact('search', 'muscle', 'equipment', 'difficulty'),
            ]);
        }

        $baseQuery = fn (): Builder => Exercise::query()
            ->where('is_global', true)
            ->where('is_active', true)
            ->where('status', 'active')
            ->whereNull('gym_id');

        $query = $baseQuery()
            ->when($search !== '', fn (Builder $q) => $q->searchCatalog($search))
            ->when($muscle !== '', fn (Builder $q) => $q->where(function (Builder $inner) use ($muscle): void {
                $inner->where('muscle_group', $muscle)->orWhere('target_muscle', $muscle)->orWhere('body_part', $muscle);
            }))
            ->when($equipment !== '', fn (Builder $q) => $q->where('equipment', $equipment))
            ->when($difficulty !== '', fn (Builder $q) => $q->where('difficulty', $difficulty))
            ->orderBy('name');

        $exercises = $query->paginate(24)->withQueryString();

        $muscles = $baseQuery()->whereNotNull('muscle_group')->where('muscle_group', '!=', '')->distinct()->orderBy('muscle_group')->pluck('muscle_group');
        $equipments = $baseQuery()->whereNotNull('equipment')->where('equipment', '!=', '')->distinct()->orderBy('equipment')->pluck('equipment');
        $difficulties = $baseQuery()->whereNotNull('difficulty')->where('difficulty', '!=', '')->distinct()->orderBy('difficulty')->pluck('difficulty');

        return view('public.exercises.index', [
            'exercises' => $exercises,
            'muscles' => $muscles,
            'equipments' => $equipments,
            'difficulties' => $difficulties,
            'filters' => compact('search', 'muscle', 'equipment', 'difficulty'),
        ]);
    }

    public function exercisesShow(Exercise $exercise, ?string $slug = null): View|RedirectResponse
    {
        abort_unless(
            $exercise->is_global
            && $exercise->is_active
            && $exercise->status === 'active'
            && $exercise->gym_id === null,
            404,
        );

        $expectedSlug = Str::slug($exercise->name);
        if ($expectedSlug !== '' && $slug !== $expectedSlug) {
            return redirect()->route('public.exercises.show', [
                'exercise' => $exercise->id,
                'slug' => $expectedSlug,
            ], 301);
        }

        $exercise->load('aliases');

        $relatedExercises = Exercise::query()
            ->where('is_global', true)
            ->where('is_active', true)
            ->where('status', 'active')
            ->whereNull('gym_id')
            ->whereKeyNot($exercise->id)
            ->when($exercise->muscle_group || $exercise->body_part, function (Builder $q) use ($exercise): void {
                $q->where(function (Builder $inner) use ($exercise): void {
                    if ($exercise->muscle_group) {
                        $inner->orWhere('muscle_group', $exercise->muscle_group);
                    }
                    if ($exercise->body_part) {
                        $inner->orWhere('body_part', $exercise->body_part);
                    }
                });
            })
            ->orderBy('name')
            ->limit(6)
            ->get();

        return view('public.exercises.show', [
            'exercise' => $exercise,
            'slug' => $expectedSlug,
            'relatedExercises' => $relatedExercises,
        ]);
    }

    public function workoutBooksIndex(Request $request): View
    {
        $search = trim((string) $request->string('search'));
        $goal = trim((string) $request->string('goal'));
        $difficulty = trim((string) $request->string('difficulty'));

        if (! Schema::hasTable('workout_books')) {
            return view('public.workout-books.index', [
                'books' => collect(),
                'goals' => collect(),
                'difficulties' => collect(),
                'filters' => compact('search', 'goal', 'difficulty'),
            ]);
        }

        $baseQuery = fn (): Builder => WorkoutBook::query()->where('status', 'published');

        $books = $baseQuery()
            ->withCount('templates')
            ->when($search !== '', function (Builder $q) use ($search): void {
                $like = '%'.$search.'%';
                $q->where(function (Builder $inner) use ($like): void {
                    $inner->where('name', 'like', $like)
                        ->orWhere('goal', 'like', $like)
                        ->orWhere('description', 'like', $like)
                        ->orWhere('equipment_profile', 'like', $like);
                });
            })
            ->when($goal !== '', fn (Builder $q) => $q->where('goal', $goal))
            ->when($difficulty !== '', fn (Builder $q) => $q->where('difficulty', $difficulty))
            ->orderByDesc('is_featured')
            ->orderBy('name')
            ->paginate(12)
            ->withQueryString();

        $goals = $baseQuery()->whereNotNull('goal')->where('goal', '!=', '')->distinct()->orderBy('goal')->pluck('goal');
        $difficulties = $baseQuery()->whereNotNull('difficulty')->where('difficulty', '!=', '')->distinct()->orderBy('difficulty')->pluck('difficulty');

        return view('public.workout-books.index', [
            'books' => $books,
            'goals' => $goals,
            'difficulties' => $difficulties,
            'filters' => compact('search', 'goal', 'difficulty'),
        ]);
    }

    public function workoutBooksShow(string $slug): View
    {
        abort_unless(Schema::hasTable('workout_books'), 404);

        $book = WorkoutBook::query()
            ->where('slug', $slug)
            ->where('status', 'published')
            ->with([
                'templates' => fn ($q) => $q->orderBy('id'),
                'templates.days' => fn ($q) => $q->orderBy('day_number'),
                'templates.days.exercises' => fn ($q) => $q->orderBy('sort_order'),
                'templates.days.exercises.exercise',
            ])
            ->firstOrFail();

        $relatedBooks = WorkoutBook::query()
            ->where('status', 'published')
            ->whereKeyNot($book->id)
            ->orderByDesc('is_featured')
            ->orderBy('name')
            ->limit(3)
            ->get();

        return view('public.workout-books.show', [
            'book' => $book,
            'relatedBooks' => $relatedBooks,
        ]);
    }

    public function foodsIndex(Request $request): View
    {
        $search = trim((string) $request->string('search'));
        $category = trim((string) $request->string('category'));

        if (! Schema::hasTable('food_catalog_items')) {
            return view('public.foods.index', [
                'foods' => collect(),
                'categories' => collect(),
                'filters' => compact('search', 'category'),
            ]);
        }

        $baseQuery = fn (): Builder => FoodCatalogItem::query()
            ->whereNull('created_by_user_id')
            ->where('is_active', true);

        $foods = $baseQuery()
            ->when($search !== '', function (Builder $q) use ($search): void {
                $like = '%'.$search.'%';
                $q->where(function (Builder $inner) use ($like): void {
                    $inner->where('name', 'like', $like)
                        ->orWhere('category', 'like', $like)
                        ->orWhere('notes', 'like', $like);
                });
            })
            ->when($category !== '', fn (Builder $q) => $q->where('category', $category))
            ->orderBy('name')
            ->paginate(24)
            ->withQueryString();

        $categories = $baseQuery()->whereNotNull('category')->where('category', '!=', '')->distinct()->orderBy('category')->pluck('category');

        return view('public.foods.index', [
            'foods' => $foods,
            'categories' => $categories,
            'filters' => compact('search', 'category'),
        ]);
    }

    public function gymsByCity(string $citySlug, GymDiscoveryService $discoveryService): View
    {
        abort_unless(Schema::hasTable('gyms'), 404);

        $availableCities = Gym::query()
            ->where('public_listing_enabled', true)
            ->where('public_listing_approval_status', 'approved')
            ->where(function ($query): void {
                $query->where('approval_status', 'approved')
                    ->orWhereNull('approval_status');
            })
            ->where('is_active', true)
            ->where('status', 'active')
            ->where('operational_access_enabled', true)
            ->whereNotNull('city')
            ->where('city', '!=', '')
            ->orderBy('city')
            ->pluck('city')
            ->unique()
            ->values();

        $matchedCity = $availableCities->first(fn (string $city): bool => Str::slug($city) === $citySlug);
        abort_if($matchedCity === null, 404);

        $gyms = $discoveryService->list([
            'city' => $matchedCity,
            'per_page' => 24,
            'page' => request()->integer('page', 1),
        ]);

        abort_if($gyms->total() === 0, 404);

        $indianCities = self::indianCities();
        $crmCity = $indianCities[$citySlug] ?? null;

        return view('public.gyms.city', [
            'cityName' => $matchedCity,
            'citySlug' => $citySlug,
            'gyms' => $gyms,
            'allCities' => $availableCities,
            'crmCity' => $crmCity,
        ]);
    }

    public function gymCrmCity(string $citySlug): View
    {
        $cities = self::indianCities();
        $city = $cities[$citySlug] ?? null;
        abort_if($city === null, 404);

        $publicGymCount = Schema::hasTable('gyms')
            ? Gym::query()
                ->where('public_listing_enabled', true)
                ->where('public_listing_approval_status', 'approved')
                ->where(function ($query): void {
                    $query->where('approval_status', 'approved')
                        ->orWhereNull('approval_status');
                })
                ->where('is_active', true)
                ->where('status', 'active')
                ->where('operational_access_enabled', true)
                ->whereRaw('LOWER(city) = ?', [Str::lower($city['name'])])
                ->count()
            : 0;

        return view('public.pages.gym-crm-city', [
            'city' => $city,
            'publicGymCount' => $publicGymCount,
            'otherCities' => collect($cities)->except($citySlug)->values(),
        ]);
    }

    public function alternativeShow(string $slug): View
    {
        $alternatives = self::alternatives();
        $alt = $alternatives[$slug] ?? null;
        abort_if($alt === null, 404);

        return view('public.pages.alternative', [
            'alt' => $alt,
            'otherAlternatives' => collect($alternatives)->except($slug)->values(),
        ]);
    }
}
