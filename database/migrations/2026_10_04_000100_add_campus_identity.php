<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;
return new class extends Migration {
    public function up(): void {
        Schema::table('users', function (Blueprint $t) {
            $t->string('username', 40)->nullable()->unique();
            $t->string('role', 16)->default('Mahasiswa');
            $t->string('status', 16)->default('pending');
            $t->timestamp('approved_at')->nullable();
            $t->json('profile')->nullable();
        });
        Schema::create('campus_settings', function (Blueprint $t) {
            $t->string('key', 80)->primary();
            $t->json('value');
            $t->timestamps();
        });
    }
    public function down(): void {
        Schema::dropIfExists('campus_settings');
        Schema::table('users', fn (Blueprint $t) => $t->dropColumn(['username','role','status','approved_at','profile']));
    }
};
