<?php
namespace App\Console\Commands;
use App\Models\User;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Validator;
class CreateCampusAdmin extends Command {
    protected $signature='campus:create-admin';
    protected $description='Buat akun Admin melalui terminal tepercaya, bukan endpoint publik';
    public function handle(): int {
        $v=['name'=>$this->ask('Nama Admin'),
            'username'=>strtolower(trim((string)$this->ask('Username Admin'))),
            'email'=>strtolower(trim((string)$this->ask('Email Admin'))),
            'password'=>$this->secret('Password (minimal 8 karakter)'),
            'password_confirmation'=>$this->secret('Ulangi password')];
        $validator=Validator::make($v,['name'=>'required|string|max:160',
            'username'=>['required','regex:/^[a-z0-9_.-]{3,40}$/','unique:users,username'],
            'email'=>'required|email|max:254|unique:users,email',
            'password'=>'required|string|min:8|max:128|confirmed']);
        if ($validator->fails()) { foreach ($validator->errors()->all() as $e) $this->error($e); return self::FAILURE; }
        $u=new User(); $u->name=$v['name']; $u->username=$v['username'];
        $u->email=$v['email']; $u->password=$v['password'];
        $u->role='admin'; $u->status='active'; $u->approved_at=now(); $u->profile=[]; $u->save();
        $this->info('Admin dibuat. Password tidak ditampilkan dan disimpan sebagai hash.');
        return self::SUCCESS;
    }
}
