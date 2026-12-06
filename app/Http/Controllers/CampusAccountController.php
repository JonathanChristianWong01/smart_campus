<?php
namespace App\Http\Controllers;
use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;
class CampusAccountController extends Controller {
    private const PROFILE_RULES = [
        'profile.name' => 'sometimes|string|max:160',
        'profile.nim' => 'sometimes|nullable|string|max:40',
        'profile.semester' => 'sometimes|nullable|integer|min:1|max:20',
        'profile.skills' => 'sometimes|nullable|string|max:1000',
        'profile.bio' => 'sometimes|nullable|string|max:2000',
    ];
    public function register(Request $r) {
        $r->merge(['username'=>strtolower(trim((string)$r->input('username'))),
            'email'=>strtolower(trim((string)$r->input('email')))]);
        $v=$r->validate([
            'name'=>'required|string|max:160',
            'username'=>['required','regex:/^[a-z0-9_.-]{3,40}$/','unique:users,username'],
            'email'=>'required|email|max:254|unique:users,email',
            'password'=>'required|string|min:8|max:128|confirmed',
            'role'=>['required',Rule::in(['Dosen','Mahasiswa'])],
        ]);
        $u=new User();
        $u->name=$v['name']; $u->username=$v['username']; $u->email=$v['email'];
        $u->password=$v['password']; $u->role=$v['role']; $u->status='pending';
        $u->profile=[]; $u->save();
        return response()->json(['message'=>'Pendaftaran menunggu persetujuan Admin.','user'=>$u],201);
    }
    public function login(Request $r) {
        $v=$r->validate(['login'=>'required|string|max:254','password'=>'required|string|max:128',
            'device_name'=>'sometimes|string|max:80']);
        $login=strtolower(trim($v['login']));
        $u=User::where('username',$login)->orWhere('email',$login)->first();
        if (!$u || !Hash::check($v['password'],$u->password)) {
            throw ValidationException::withMessages(['login'=>['Login atau password salah.']]);
        }
        abort_unless($u->status==='active',403,'Akun belum aktif atau dinonaktifkan.');
        $expiry=now()->addHours(12);
        $token=$u->createToken($v['device_name']??'Smart Campus',['*'],$expiry);
        return response()->json(['token'=>$token->plainTextToken,'token_type'=>'Bearer',
            'expires_at'=>$expiry->toIso8601String(),'user'=>$u]);
    }
    public function me(Request $r) { return response()->json(['user'=>$r->user()]); }
    public function logout(Request $r) {
        $r->user()->currentAccessToken()?->delete();
        return response()->json(['message'=>'Logout berhasil.']);
    }
    public function profile(Request $r) {
        $v=$r->validate(['name'=>'sometimes|string|max:160','profile'=>'sometimes|array:name,nim,semester,skills,bio']+self::PROFILE_RULES);
        $u=$r->user();
        if (array_key_exists('name',$v)) $u->name=$v['name'];
        if (array_key_exists('profile',$v)) {
            $profile=array_merge($u->profile??[],$v['profile']);
            if (array_key_exists('name',$profile)) { $u->name=$profile['name']; unset($profile['name']); }
            $u->profile=$profile;
        }
        $u->save(); return response()->json(['user'=>$u]);
    }
    public function password(Request $r) {
        $v=$r->validate(['current_password'=>'required|string|max:128','password'=>'required|string|min:8|max:128|confirmed']);
        $u=$r->user();
        if (!Hash::check($v['current_password'],$u->password)) {
            throw ValidationException::withMessages(['current_password'=>['Password lama salah.']]);
        }
        DB::transaction(function () use ($u,$v) {
            $u->password=$v['password']; $u->save(); $u->tokens()->delete();
        });
        return response()->json(['message'=>'Password diubah. Semua token dicabut; login kembali.']);
    }
    private function admin(Request $r): void { abort_unless($r->user()->role==='admin',403,'Khusus Admin.'); }
    public function users(Request $r) {
        $this->admin($r);
        $v=$r->validate(['status'=>['sometimes',Rule::in(['pending','active','disabled'])]]);
        $q=User::query()->orderBy('id');
        if (isset($v['status'])) $q->where('status',$v['status']);
        return response()->json($q->paginate(30));
    }
    public function status(Request $r, User $user) {
        $this->admin($r);
        $v=$r->validate(['status'=>['required',Rule::in(['active','disabled'])]]);
        abort_if($user->role==='admin',403,'Status Admin tidak diubah melalui endpoint ini.');
        DB::transaction(function () use ($user,$v) {
            $user->status=$v['status'];
            if ($v['status']==='active' && !$user->approved_at) $user->approved_at=now();
            $user->save();
            if ($v['status']==='disabled') $user->tokens()->delete();
        });
        return response()->json(['user'=>$user]);
    }
    public function settings(Request $r) {
        $rows=DB::table('campus_settings')->get(); $out=[];
        foreach ($rows as $row) $out[$row->key]=json_decode($row->value,true);
        return response()->json(['settings'=>(object)$out]);
    }
    public function saveSettings(Request $r) {
        $this->admin($r);
        $v=$r->validate(['campus_name'=>'sometimes|string|max:160',
            'announcement'=>'sometimes|nullable|string|max:2000',
            'library_fine_per_day'=>'sometimes|integer|min:0|max:1000000']);
        DB::transaction(function () use ($v) {
            foreach ($v as $key=>$value) {
                $existing=DB::table('campus_settings')->where('key',$key)->exists();
                $data=['value'=>json_encode($value,JSON_THROW_ON_ERROR),'updated_at'=>now()];
                if (!$existing) $data['created_at']=now();
                DB::table('campus_settings')->updateOrInsert(['key'=>$key],$data);
            }
        });
        return $this->settings($r);
    }
}
