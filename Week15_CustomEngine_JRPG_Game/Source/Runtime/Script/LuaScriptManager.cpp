#include "EnginePCH.h"
#include "LuaScriptManager.h"

#include "LuaBindings.h"
#include "Core/Misc/Paths.h"
#include <sol/sol.hpp>
#include <shellapi.h>

#include <chrono>
#include <fstream>

struct FLuaScriptManager::FModuleCache
{
	struct FEntry
	{
		FString Path;
		fs::file_time_type WriteTime;
		sol::object Value;        // 모듈이 돌려준 값
		bool bLoading = false;    // 실행 중 (순환 require 검사)
		bool bFailed = false;     // 마지막 실행이 실패. 다시 require하면 다시 실행한다
	};
	TMap<FString, FEntry> Entries;
	TArray<FString> LoadingStack;  // 에러 메시지용 require 사슬
	std::chrono::steady_clock::time_point LastPoll{};
};

namespace
{
	constexpr auto ModulePollInterval = std::chrono::milliseconds(500);

	// "Battle.jrpg_battle" → "Battle/jrpg_battle.lua". 이름 규칙에 맞지 않으면 빈 문자열
	FString ModuleNameToRelativePath(const FString& Name)
	{
		if (Name.empty() || Name.front() == '.' || Name.back() == '.')
			return {};
		FString Relative;
		char Prev = 0;
		for (char C : Name)
		{
			const bool bWord = (C >= 'a' && C <= 'z') || (C >= 'A' && C <= 'Z') || (C >= '0' && C <= '9') || C == '_';
			if (C == '.')
			{
				if (Prev == '.') return {};
				Relative += '/';
			}
			else if (bWord) Relative += C;
			else return {};
			Prev = C;
		}
		return Relative + ".lua";
	}

	bool ReadModuleFile(const fs::path& Path, FString& OutText)
	{
		std::ifstream File(Path, std::ios::binary);
		if (!File)
			return false;
		OutText.assign(std::istreambuf_iterator<char>(File), std::istreambuf_iterator<char>());
		return true;
	}
}

FLuaScriptManager& FLuaScriptManager::Get()
{
	static FLuaScriptManager Instance;
	return Instance;
}

FLuaScriptManager::FLuaScriptManager()
	: Modules(std::make_unique<FModuleCache>())
{
}

FLuaScriptManager::~FLuaScriptManager()
{
	Shutdown();
}

void FLuaScriptManager::ResetModules()
{
	// 실행 중인 require 안에서 비우면 바깥 require가 지워진 항목을 쓰게 된다
	if (!Modules->LoadingStack.IsEmpty())
	{
		HTR_LOG(Warning, "[Lua] ResetModules ignored while a module is loading");
		return;
	}
	Modules->Entries.Empty();
	++ModuleGeneration;
}

void FLuaScriptManager::PollModuleChanges()
{
	const auto Now = std::chrono::steady_clock::now();
	if (Now - Modules->LastPoll < ModulePollInterval)
		return;
	Modules->LastPoll = Now;

	for (const auto& [Name, Entry] : Modules->Entries)
	{
		std::error_code Ec;
		const fs::file_time_type WriteTime = fs::last_write_time(ToPath(Entry.Path), Ec);
		if (Ec || WriteTime == Entry.WriteTime)
			continue;

		HTR_LOG(Info, "[Lua] Module changed: {} → reloading all scripts", Name);
		ResetModules();
		return;
	}
}

sol::object FLuaScriptManager::Require(const FString& Name)
{
	sol::state& Lua = GetState();

	const FString Relative = ModuleNameToRelativePath(Name);
	if (Relative.empty())
		throw sol::error("require: bad module name '" + Name + "' (use letters, digits, _ and . for folders)");

	if (FModuleCache::FEntry* Found = Modules->Entries.Find(Name))
	{
		if (Found->bLoading)
		{
			FString Chain;
			for (const FString& Loading : Modules->LoadingStack)
				Chain += Loading + " -> ";
			throw sol::error("require: circular dependency " + Chain + Name);
		}
		if (!Found->bFailed)
			return Found->Value;
	}

	const FString Path = FPaths::ProjectScriptsPath(Relative);
	const fs::path FilePath = ToPath(Path);
	FString Code;
	if (!ReadModuleFile(FilePath, Code))
		throw sol::error("require: module '" + Name + "' not found (" + Path + ")");

	FModuleCache::FEntry& Entry = Modules->Entries.FindOrAdd(Name);
	Entry.Path = Path;
	std::error_code Ec;
	Entry.WriteTime = fs::last_write_time(FilePath, Ec);
	Entry.Value = sol::object();
	Entry.bLoading = true;
	Entry.bFailed = false;
	Modules->LoadingStack.Add(Name);

	// 모듈 전용 environment. 전역(엔진 함수)은 읽을 수 있고, 모듈 안의 전역 대입은 이 모듈에만 남는다
	sol::environment Env(Lua, sol::create, Lua.globals());
	sol::protected_function_result Result = Lua.safe_script(Code, Env, sol::script_pass_on_error, "@" + Path);

	Modules->LoadingStack.Pop();
	// 실행 중 TMap이 커지며 Entry 참조가 무효가 될 수 있으므로 다시 찾는다
	FModuleCache::FEntry& Done = *Modules->Entries.Find(Name);
	Done.bLoading = false;

	if (!Result.valid())
	{
		Done.bFailed = true;
		sol::error Err = Result;
		throw sol::error("require '" + Name + "' failed:\n" + Err.what());
	}

	// Lua 규칙과 같이 아무것도 돌려주지 않으면 true
	sol::object Value = Result.return_count() > 0 ? Result.get<sol::object>(0) : sol::object(sol::lua_nil);
	Done.Value = Value.valid() && Value.get_type() != sol::type::lua_nil ? Value : sol::make_object(Lua, true);
	return Done.Value;
}

void FLuaScriptManager::Initialize()
{
	if (State)
		return;

	State = new sol::state();

	State->open_libraries(sol::lib::base, sol::lib::math, sol::lib::string,
		sol::lib::table, sol::lib::coroutine);

	State->set_function("print", [](sol::this_state S, sol::variadic_args Args)
		{
			sol::state_view Lua(S);
			sol::protected_function ToString = Lua["tostring"];

			FString Line;
			for (auto Arg : Args)
			{
				if (!Line.empty())
					Line += "\t";
				sol::protected_function_result Str = ToString(Arg);
				Line += Str.valid() ? Str.get<FString>() : FString("<?>");
			}
			HTR_LOG(Info, "[Lua] {}", Line);
		});

	FLuaBindings::Register(*State);

	State->set_function("require", [this](const FString& Name) { return Require(Name); });
}

void FLuaScriptManager::Shutdown()
{
	// 캐시의 sol::object가 상태를 참조하므로 상태보다 먼저 지운다
	if (Modules)
	{
		Modules->Entries.Empty();
		Modules->LoadingStack.Empty();
	}
	delete State;
	State = nullptr;
}

sol::state& FLuaScriptManager::GetState()
{
	if (!State)
		Initialize();
	return *State;
}

FString FLuaScriptManager::MakeScriptPath(const FString& SceneName, const FString& ActorName)
{
	return FPaths::ProjectScriptsPath(SceneName + "_" + ActorName + ".lua");
}

FString FLuaScriptManager::GetTemplatePath()
{
	// 프로젝트에 Content/Scripts/template.lua가 있으면 그것을 쓰고, 없으면 엔진 리소스의 기본 템플릿을 쓴다.
	const FString ProjectTemplate = FPaths::ProjectScriptsPath("template.lua");
	std::error_code Ec;
	if (fs::exists(ToPath(ProjectTemplate), Ec))
		return ProjectTemplate;
	return FPaths::ResolveEngineResourcePath("Engine/Scripts/template.lua");
}

bool FLuaScriptManager::CreateScriptFromTemplate(const FString& Path)
{
	std::error_code Ec;
	const fs::path Dest = ToPath(Path);

	// 같은 이름 파일이 이미 있으면 덮어쓰지 않고 연결만 한다 (실수로 작업한 코드를 날리지 않게)
	if (fs::exists(Dest, Ec))
	{
		HTR_LOG(Info, "[Lua] Connect To Existing Script: {}", Path);
		return true;
	}

	fs::create_directories(Dest.parent_path(), Ec);
	if (!fs::copy_file(ToPath(GetTemplatePath()), Dest, Ec))
	{
		HTR_LOG(Error, "[Lua] Failed To Copy Template: {} → {}", GetTemplatePath(), Path);
		return false;
	}

	HTR_LOG(Info, "[Lua] Create Script: {}", Path);
	return true;
}

bool FLuaScriptManager::OpenScriptInEditor(const FString& Path)
{
	std::error_code Ec;
	const fs::path Full = fs::absolute(ToPath(Path), Ec);

	auto Open = [&](const wchar_t* File, const wchar_t* Params)
		{
			HINSTANCE R = ShellExecuteW(nullptr, L"open", File, Params, nullptr, SW_SHOWNORMAL);
			return reinterpret_cast<INT_PTR>(R);
		};

	INT_PTR Result = Open(Full.c_str(), nullptr);
	if (Result == SE_ERR_NOASSOC)
	{
		// .lua에 연결된 프로그램이 없는 PC는 메모장으로 열기
		Result = Open(L"notepad.exe", Full.c_str());
	}

	if (Result <= 32)
	{
		HTR_LOG(Error, "[Lua] 편집기를 열 수 없습니다 (코드 : {}): {}", static_cast<int>(Result), Path);
		return false;
	}

	return true;
}
