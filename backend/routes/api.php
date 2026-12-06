<?php
use Illuminate\Support\Facades\Route;
use App\Http\Controllers\CampusAccountController as Accounts;
use App\Http\Middleware\CampusActive;
Route::prefix('v1')->group(function () {
    Route::get('/health', fn () => response()->json(['service'=>'Smart Campus API','status'=>'ok']));
    Route::post('/register',[Accounts::class,'register'])->middleware('throttle:5,1');
    Route::post('/login',[Accounts::class,'login'])->middleware('throttle:10,1');
    Route::middleware(['auth:sanctum',CampusActive::class,'throttle:120,1'])->group(function () {
        Route::get('/me',[Accounts::class,'me']);
        Route::post('/logout',[Accounts::class,'logout']);
        Route::patch('/profile',[Accounts::class,'profile']);
        Route::put('/password',[Accounts::class,'password']);
        Route::get('/settings',[Accounts::class,'settings']);
        Route::put('/settings',[Accounts::class,'saveSettings']);
        Route::get('/admin/users',[Accounts::class,'users']);
        Route::patch('/admin/users/{user}/status',[Accounts::class,'status']);
    });
});

require __DIR__.'/campus_academics.php';

require __DIR__.'/campus_setup.php';
