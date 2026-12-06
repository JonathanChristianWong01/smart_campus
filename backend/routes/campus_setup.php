<?php
use Illuminate\Support\Facades\Route;
use App\Http\Controllers\CampusSetupController;
Route::prefix('v1/setup')->group(function(){
 Route::get('status',[CampusSetupController::class,'status'])->middleware('throttle:30,1');
 Route::post('admin',[CampusSetupController::class,'create'])->middleware('throttle:5,1');
});
