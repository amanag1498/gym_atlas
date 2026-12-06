<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Http\Controllers\Controller;
use App\Http\Resources\Gym\CityResource;
use App\Http\Resources\Gym\FacilityResource;
use App\Models\City;
use App\Models\Facility;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class GymCatalogController extends Controller
{
    public function facilities(Request $request): JsonResponse
    {
        $facilities = Facility::query()
            ->where('is_active', true)
            ->where(function ($query): void {
                $query->whereNull('status')->orWhere('status', 'active');
            })
            ->orderBy('name')
            ->get();

        return $this->success(
            FacilityResource::collection($facilities),
            'Facilities catalog fetched successfully.',
        );
    }

    public function cities(Request $request): JsonResponse
    {
        $cities = City::query()
            ->where('is_active', true)
            ->orderBy('name')
            ->get();

        return $this->success(
            CityResource::collection($cities),
            'Cities catalog fetched successfully.',
        );
    }
}
