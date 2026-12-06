<?php

namespace App\Http\Controllers\Api\Gym\Communication;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Models\WhatsAppBusinessAccount;
use App\Models\WhatsAppConversation;
use App\Models\WhatsAppMessage;
use App\Models\WhatsAppTemplate;
use App\Services\Authorization\ScopeResolver;
use App\Services\WhatsApp\MetaWhatsAppClient;
use App\Services\WhatsApp\WhatsAppTemplateParameterService;
use Illuminate\Http\Request;

class WhatsAppInboxController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly MetaWhatsAppClient $meta,
        private readonly WhatsAppTemplateParameterService $templateParameters,
    ) {}

    public function index(Request $request)
    {
        $account = $this->account($request);
        $paginator = WhatsAppConversation::query()
            ->where('whatsapp_business_account_id', $account->id)
            ->with(['phoneNumber'])
            ->withCount('messages')
            ->latest('last_message_at')
            ->paginate((int) $request->integer('per_page', 25));

        return $this->paginated($paginator, $paginator->getCollection(), 'WhatsApp conversations fetched successfully.');
    }

    public function show(Request $request, WhatsAppConversation $conversation)
    {
        $conversation = $this->conversation($request, $conversation);

        return $this->success([
            'conversation' => $conversation,
            'messages' => $conversation->messages()->latest('id')->paginate((int) $request->integer('per_page', 50)),
        ], 'WhatsApp conversation fetched successfully.');
    }

    public function reply(Request $request, WhatsAppConversation $conversation)
    {
        $validated = $request->validate([
            'body' => ['nullable', 'string', 'max:4096', 'required_without:whatsapp_template_id'],
            'whatsapp_template_id' => ['nullable', 'integer', 'required_without:body'],
            'template_parameters' => ['nullable', 'array'],
            'template_parameters_text' => ['nullable', 'string', 'max:4000'],
        ]);
        $conversation = $this->conversation($request, $conversation)->load('phoneNumber');
        $account = $this->account($request)->loadMissing('gym');
        $windowOpen = $conversation->service_window_expires_at?->isFuture() === true;

        if (empty($validated['whatsapp_template_id']) && ! empty($validated['body'])) {
            abort_unless($windowOpen, 422, 'The 24-hour service window is closed. Use an approved template.');
            $messageId = $this->meta->sendText(
                $conversation->phoneNumber->phone_number_id,
                (string) $account->access_token,
                $conversation->contact_wa_id,
                $validated['body'],
            );
            $type = 'text';
            $payload = ['body' => $validated['body']];
        } else {
            $template = WhatsAppTemplate::query()
                ->where('whatsapp_business_account_id', $account->id)
                ->whereKey($validated['whatsapp_template_id'])
                ->where('status', 'approved')
                ->firstOrFail();

            $rawParameters = $validated['template_parameters'] ?? null;
            if ($rawParameters === null && filled($validated['template_parameters_text'] ?? null)) {
                $rawParameters = collect(preg_split('/\r\n|\r|\n/', (string) $validated['template_parameters_text']))
                    ->map(fn (string $line): string => trim($line))
                    ->filter()
                    ->values()
                    ->all();
            }
            $rawParameters ??= [];

            if ($this->isComponentObjectList($rawParameters)) {
                $components = $rawParameters;
                $payload = ['template_id' => $template->id, 'components' => $components];
            } else {
                $values = $this->templateParameters->validate($template, $rawParameters);
                $memberName = $conversation->contact_name
                    ?: ($conversation->user_id ? User::query()->whereKey($conversation->user_id)->value('name') : null)
                    ?: 'Member';
                $components = $this->templateParameters->componentsFromReplacements($values, [
                    '{member_name}' => $memberName,
                    '{notification_title}' => '',
                    '{notification_message}' => '',
                    '{gym_name}' => $account->gym?->name ?? 'Gym Atlas',
                    '{branch_name}' => 'your branch',
                ]);
                $payload = [
                    'template_id' => $template->id,
                    'components' => $components,
                    'parameter_values' => $values,
                ];
            }

            $messageId = $this->meta->sendTemplate(
                $conversation->phoneNumber->phone_number_id,
                (string) $account->access_token,
                $conversation->contact_wa_id,
                $template->name,
                $template->language,
                $components,
            );
            $type = 'template';
        }

        $message = WhatsAppMessage::query()->create([
            'whatsapp_conversation_id' => $conversation->id,
            'provider_message_id' => $messageId,
            'direction' => 'outbound',
            'message_type' => $type,
            'body' => $validated['body'] ?? null,
            'payload' => $payload,
            'status' => 'sent',
            'sent_at' => now(),
        ]);
        $conversation->forceFill(['last_message_at' => now()])->save();

        return $this->success($message, 'WhatsApp reply sent successfully.', 201);
    }

    /**
     * @param  array<mixed>  $items
     */
    private function isComponentObjectList(array $items): bool
    {
        if ($items === []) {
            return false;
        }

        $first = reset($items);

        return is_array($first) && isset($first['type']);
    }

    private function account(Request $request): WhatsAppBusinessAccount
    {
        $gym = $this->scopeResolver->resolveGym($request);

        return WhatsAppBusinessAccount::query()
            ->where('gym_id', $gym->id)
            ->where('status', 'connected')
            ->where('health_status', 'healthy')
            ->where(fn ($query) => $query->whereNull('token_expires_at')->orWhere('token_expires_at', '>', now()))
            ->firstOrFail();
    }

    private function conversation(Request $request, WhatsAppConversation $conversation): WhatsAppConversation
    {
        $account = $this->account($request);

        return WhatsAppConversation::query()
            ->where('whatsapp_business_account_id', $account->id)
            ->findOrFail($conversation->id);
    }
}
