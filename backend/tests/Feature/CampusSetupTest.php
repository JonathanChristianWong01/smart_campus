<?php
namespace Tests\Feature;
use Tests\TestCase;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Hash;
class CampusSetupTest extends TestCase {
 use RefreshDatabase;
 private function payload(): array {return ['name'=>'Setup Test','username'=>'setup_test','email'=>'setup@example.test','password'=>'example-test-123','password_confirmation'=>'example-test-123','setup_code'=>str_repeat('x',40)];}
 public function test_status_changes_after_one_time_setup(): void {
  config(['campus_setup.code'=>str_repeat('x',40)]);
  $this->getJson('/api/v1/setup/status')->assertOk()->assertJsonPath('needs_admin',true);
  $this->postJson('/api/v1/setup/admin',$this->payload())->assertCreated();
  $u=User::where('role','admin')->firstOrFail();$this->assertSame('active',$u->status);$this->assertTrue(Hash::check('example-test-123',$u->password));
  $this->getJson('/api/v1/setup/status')->assertOk()->assertJsonPath('needs_admin',false);
  $v=$this->payload();$v['username']='second_admin';$v['email']='second@example.test';
  $this->postJson('/api/v1/setup/admin',$v)->assertConflict();
  $this->assertSame(1,User::where('role','admin')->count());
 }
 public function test_missing_or_wrong_server_secret_is_denied(): void {
  config(['campus_setup.code'=>'']);$this->postJson('/api/v1/setup/admin',$this->payload())->assertForbidden();
  config(['campus_setup.code'=>str_repeat('y',40)]);$this->postJson('/api/v1/setup/admin',$this->payload())->assertForbidden();$this->assertDatabaseCount('users',0);
 }
 public function test_existing_admin_blocks_bootstrap_even_when_disabled(): void {
  config(['campus_setup.code'=>str_repeat('x',40)]);$u=User::factory()->create();$u->role='admin';$u->status='disabled';$u->save();
  $this->getJson('/api/v1/setup/status')->assertJsonPath('needs_admin',false);
  $this->postJson('/api/v1/setup/admin',$this->payload())->assertConflict();$this->assertDatabaseCount('users',1);
 }
}
