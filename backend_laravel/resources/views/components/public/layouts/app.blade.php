@props([
    'pageTitle' => null,
    'pageDescription' => null,
    'canonical' => null,
    'socialImage' => null,
    'socialImageAlt' => null,
    'robots' => 'index, follow',
    'schemas' => [],
])

@include('public.layouts.app', [
    'pageTitle' => $pageTitle,
    'pageDescription' => $pageDescription,
    'canonical' => $canonical,
    'socialImage' => $socialImage,
    'socialImageAlt' => $socialImageAlt,
    'robots' => $robots,
    'schemas' => $schemas,
    'head' => $head ?? null,
    'slot' => $slot,
])
