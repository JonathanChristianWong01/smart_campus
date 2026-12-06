<?php
namespace App\Http\Middleware;
use Closure;
use Illuminate\Http\Request;
class CampusActive {
    public function handle(Request $r, Closure $next) {
        abort_unless($r->user() && $r->user()->status === 'active', 403, 'Akun belum aktif atau dinonaktifkan.');
        return $next($r);
    }
}
