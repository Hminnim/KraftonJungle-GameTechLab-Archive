#pragma once

#include <sol/forward.hpp>
#include <memory>

class AActor;

// sol::state 하나를 엔진 전체가 공유한다. 액터별 격리는 FLuaScriptInstance의 environment로 한다.
// 담당: A, 소비자: B (FLuaBindings::Register에 GetState를 넘긴다)
//
// 모듈 (require):
//   local Evo = require("jrpg_evolution")      -- Content/Scripts/jrpg_evolution.lua
//   local Data = require("Data.jrpg_data_party") -- Content/Scripts/Data/jrpg_data_party.lua
//   모듈 파일은 처음 require될 때 한 번만 실행되고, 돌려준 값(보통 테이블)을 모든 액터 스크립트가 같이 쓴다.
//   모듈은 자기 environment(전역을 읽을 수 있음)에서 실행되므로 obj, script_state가 없다. 액터가 필요하면 인자로 받는다.
//   모듈 캐시는 게임 월드가 BeginPlay할 때마다 비운다 (PIE 시작, 레벨 전환). 레벨을 넘는 값은 SetGameValue로 넘긴다.
//   PIE 중 모듈 파일이 바뀌면 캐시를 비우고 모든 액터 스크립트를 다시 Load한다.
class FLuaScriptManager
{
public:
	static FLuaScriptManager& Get();

	// open_libraries, print → OutputLog 연결, FLuaBindings::Register, require 등록
	void Initialize();
	void Shutdown();

	sol::state& GetState();

	// ── 모듈 ──
	// 캐시를 비운다. UWorld::BeginPlay(게임 월드)가 부른다
	void ResetModules();
	// 모듈 캐시가 비워질 때마다 1 증가. 액터 스크립트가 자기가 Load한 세대와 다르면 다시 Load한다
	uint64 GetModuleGeneration() const { return ModuleGeneration; }
	// 불러온 모듈 파일(실패한 것 포함)의 수정 시각을 확인해 바뀌었으면 ResetModules. 내부에서 0.5초 간격으로 제한한다
	void PollModuleChanges();

	// ── 지금 Lua를 실행 중인 액터 ──
	// 엔진 함수(PlaySound2D, GetActorByName, StartCoroutine 등)는 호출한 함수의 environment에서 obj를 찾아 월드를 안다.
	// 모듈 함수에는 obj가 없으므로, C++이 Lua를 부르는 곳(스크립트 Load/Tick/이벤트, 코루틴, 버튼 클릭, 애님 콜백)에서
	// 이 값을 설정해 두고 obj가 없을 때 이것을 쓴다.
	AActor* GetCurrentOwner() const { return CurrentOwner; }
	struct FScopedOwner
	{
		explicit FScopedOwner(AActor* Owner) : Prev(Get().CurrentOwner) { Get().CurrentOwner = Owner; }
		~FScopedOwner() { Get().CurrentOwner = Prev; }
		FScopedOwner(const FScopedOwner&) = delete;
		FScopedOwner& operator=(const FScopedOwner&) = delete;
	private:
		AActor* Prev;
	};

	// 씬이름_액터이름.lua 규칙과 템플릿 경로
	static FString MakeScriptPath(const FString& SceneName, const FString& ActorName);
	static FString GetTemplatePath();

	// template.lua를 Path로 복제한다. 이미 있으면 덮어쓰지 않고 true
	bool CreateScriptFromTemplate(const FString& Path);
	// 기본 연결 프로그램으로 연다. ShellExecute 반환값 ≤ 32이면 false
	bool OpenScriptInEditor(const FString& Path);

	static fs::path ToPath(const FString& Utf8)
	{
		return fs::path(std::u8string(Utf8.begin(), Utf8.end()));
	}

	static FString FromPath(const fs::path& Path)
	{
		const std::u8string U8 = Path.u8string();
		return FString(U8.begin(), U8.end());
	}

	bool bEnableHotReload = true;

private:
	FLuaScriptManager();
	~FLuaScriptManager();

	// require 본체. 실패하면 sol::error를 던져 부른 쪽 Lua 에러가 된다
	sol::object Require(const FString& Name);

	sol::state* State = nullptr;
	AActor* CurrentOwner = nullptr;

	struct FModuleCache;   // sol 타입을 cpp에 숨긴다
	std::unique_ptr<FModuleCache> Modules;
	uint64 ModuleGeneration = 0;
};
