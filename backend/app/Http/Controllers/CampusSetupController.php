<?php
namespace App\Http\Controllers;
use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\Rule;
class CampusSetupController extends Controller {
 public function status(){
  return response()->json(['needs_admin'=>!User::where('role','admin')->exists()])->header('Cache-Control','no-store');
 }
 public function create(Request $r){
  // No role supplied by the caller is trusted. Setup code is server-only config.
  $r->merge(['username'=>strtolower(trim((string)$r->input('username'))),'email'=>strtolower(trim((string)$r->input('email')))]);
  $v=$r->validate(['name'=>'required|string|max:160','username'=>['required','regex:/^[a-z0-9_.-]{3,40}$/',Rule::unique('users','username')],'email'=>'required|email|max:254|unique:users,email','password'=>'required|string|min:8|max:128|confirmed','setup_code'=>'required|string|max:256']);
  $expected=(string)config('campus_setup.code');
  abort_unless(strlen($expected)>=32 && hash_equals($expected,$v['setup_code']),403,'Penyiapan tidak diizinkan.');
  // Requires stage 2 singleton; fail closed if migration is absent.
  abort_unless(Schema::hasTable('academic_locks'),503,'Pasang migrasi tahap 2 dahulu.');
  return DB::transaction(function()use($v){
   $lock=DB::table('academic_locks')->where('id',1)->lockForUpdate()->first();
   abort_unless($lock,503,'Lock penyiapan tidak tersedia.');
   abort_if(User::where('role','admin')->exists(),409,'Admin server sudah tersedia. Gunakan akun yang ada.');
   $u=new User();$u->name=$v['name'];$u->username=$v['username'];$u->email=$v['email'];$u->password=$v['password'];$u->role='admin';$u->status='active';$u->approved_at=now();$u->profile=[];$u->save();
   return response()->json(['message'=>'Admin pertama berhasil dibuat. Silakan login.'],201)->header('Cache-Control','no-store');
  });
 }
}
