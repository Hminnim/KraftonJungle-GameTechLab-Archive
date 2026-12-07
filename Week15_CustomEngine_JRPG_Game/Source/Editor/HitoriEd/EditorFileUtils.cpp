#include "EnginePCH.h"
#include "Editor/HitoriEd/EditorFileUtils.h"
#include "Editor/EditorUI/EditorDialogs.h"

#include "Core/EngineLog.h"
#include "Core/CoreGlobals.h"
#include <commdlg.h>
#include <shellapi.h>
#include <fstream>
#include "Serialization/JsonArchive.h"
#include "Engine/World.h"
#include "Engine/Level.h"
#include "Landscape/Landscape.h"
#include "Editor/Asset/FbxImporter/FbxImporter.h"
#include "Editor/Asset/SkeletonAssetUtils.h"
 
FString FEditorFileUtils::CurrentScenePath = "";

void FEditorFileUtils::ImportFbx(EFbxImportMode Mode)
{
	wchar_t FilePath[32768] = {};
	OPENFILENAMEW Dialog = {};
	Dialog.lStructSize = sizeof(Dialog);
	Dialog.hwndOwner = GetActiveWindow();
	Dialog.lpstrFile = FilePath;
	Dialog.nMaxFile = static_cast<DWORD>(std::size(FilePath));
	Dialog.lpstrFilter = L"FBX Files (*.fbx)\0*.fbx\0";
	Dialog.lpstrTitle = Mode == EFbxImportMode::Static ? L"Import Static Mesh" : L"Import Skeletal Mesh";
	Dialog.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
	if (!GetOpenFileNameW(&Dialog))
	{
		const DWORD Error = CommDlgExtendedError();
		if (Error != 0) HTR_LOG(Error, "FBX file dialog failed: {}", Error);
		return;
	}

	// 파일 선택의 UTF-16 경로를 Importer가 받는 UTF-8로 변환한다.
	const auto Utf8 = std::filesystem::path(FilePath).generic_u8string();
	auto Import = [Source = FString(Utf8.begin(), Utf8.end()), Mode](const FString& SkeletonPath)
	{
		FFbxImportResult Result;
		FString Error;
		if (!FFbxImporter::ImportToAssets(Source, Mode, Result, Error, SkeletonPath))
		{
			HTR_LOG(Error, "FBX Import failed: {}", Error);
			EditorDialogs::ShowMessage(EEditorDialogType::Error, "FBX Import", Error);
		}
		// 성공·skip·경고는 Importer가 기록하므로 여기서 다시 출력하지 않는다.
	};

	// 이미 있는 스켈레톤을 고르면 그 스켈레톤의 애니메이션을 새 메시가 함께 쓴다 (Unreal 임포트 창의 Skeleton 항목)
	const TArray<FString> Skeletons = Mode == EFbxImportMode::Skeletal ? SkeletonAssetUtils::FindSkeletonPaths() : TArray<FString>();
	if (Skeletons.IsEmpty())
	{
		Import(FString());
		return;
	}
	TArray<FString> Choices;
	Choices.Add("Automatic (keep current or create new)");
	Choices.Append(Skeletons);
	EditorDialogs::ShowChoice("Import Skeletal Mesh", "Skeleton to use. Meshes that share a skeleton share its animations.",
		Choices, "Import", [Import, Skeletons](int32 Choice)
		{
			Import(Choice > 0 ? Skeletons[Choice - 1] : FString());
		});
}

bool FEditorFileUtils::RunCommandLineImport()
{
	int32 Count = 0;
	LPWSTR* Args = CommandLineToArgvW(GetCommandLineW(), &Count);
	if (!Args) return false;
	std::filesystem::path ListPath;
	constexpr std::wstring_view Prefix = L"-ImportFbx=";
	for (int32 Index = 1; Index < Count; ++Index)
	{
		const std::wstring_view Arg = Args[Index];
		if (Arg.size() > Prefix.size() && _wcsnicmp(Arg.data(), Prefix.data(), Prefix.size()) == 0)
			ListPath = std::filesystem::path(Arg.substr(Prefix.size()));
	}
	LocalFree(Args);
	if (ListPath.empty()) return false;

	std::filesystem::path LogPath = ListPath;
	LogPath += ".log";
	std::ofstream Log(LogPath, std::ios::binary | std::ios::trunc);
	std::ifstream List(ListPath, std::ios::binary);
	int32 Succeeded = 0, Failed = 0;
	if (!List)
	{
		const auto Utf8 = ListPath.generic_u8string();
		Log << "ERROR cannot open list: " << std::string(Utf8.begin(), Utf8.end()) << "\n";
		Failed = 1;
	}
	std::string Line;
	while (List && std::getline(List, Line))
	{
		if (!Line.empty() && Line.back() == '\r') Line.pop_back();
		if (Line.size() >= 3 && static_cast<unsigned char>(Line[0]) == 0xEF) Line.erase(0, 3); // UTF-8 BOM
		if (Line.empty() || Line[0] == '#') continue;

		TArray<FString> Fields;
		size_t Start = 0;
		for (size_t Bar = Line.find('|'); ; Bar = Line.find('|', Start))
		{
			Fields.Add(Line.substr(Start, Bar == std::string::npos ? std::string::npos : Bar - Start));
			if (Bar == std::string::npos) break;
			Start = Bar + 1;
		}
		const bool bSkeletal = Fields[0] == "skeletal";
		if ((!bSkeletal && Fields[0] != "static") || Fields.Num() < 2)
		{
			Log << "ERROR bad line: " << Line << "\n";
			++Failed;
			continue;
		}
		const FString SkeletonPath = bSkeletal && Fields.Num() >= 3 ? Fields[2] : FString();
		FFbxImportResult Result;
		FString Error;
		// 넷째 칸 "inplace": 루트 본의 수평 이동을 빼고 임포트한다 (루트 모션이 든 믹사모 애니)
		FFbxAnimationImportOptions AnimationOptions;
		AnimationOptions.bInPlace = bSkeletal && Fields.Num() >= 4 && Fields[3] == "inplace";
		const bool bOk = FFbxImporter::ImportToAssets(Fields[1], bSkeletal ? EFbxImportMode::Skeletal : EFbxImportMode::Static, Result, Error, SkeletonPath, AnimationOptions);
		if (bOk)
		{
			++Succeeded;
			Log << "OK " << Fields[1] << (Result.bSkipped ? " (unchanged, skipped)" : "") << "\n";
			for (const FString& Path : Result.Paths) Log << "  mesh " << Path << "\n";
			for (const FString& Path : Result.AnimationPaths) Log << "  anim " << Path << "\n";
		}
		else
		{
			++Failed;
			Log << "FAIL " << Fields[1] << " : " << Error << "\n";
		}
		for (const FString& Warning : Result.Warnings) Log << "  warn " << Warning << "\n";
		Log.flush();
	}
	Log << "DONE ok=" << Succeeded << " failed=" << Failed << "\n";
	Log.close();
	RequestEngineExit("FBX command line import finished");
	return true;
}

bool FEditorFileUtils::NewScene(UWorld* World)
{
	if (!World)
		return false;

	World->ClearWorld();
	// 빈 레벨도 "로드된 레벨"로 알린다. 그래야 새 씬에 놓은 지형을 다시 열었을 때 같은 경로를 탄다.
	World->NotifyLevelLoaded(FString());

	CurrentScenePath.clear();

	return true;
}

// [B] Landscape 모드에서 고친 지형 높이를 각 지형의 HeightmapPath 파일에 쓴다.
// 높이는 .scene에 들어가지 않고 하이트맵 파일에 있으므로, 씬을 저장할 때 같이 써야 다음에 열 때 남아 있다.
// 하나라도 쓰지 못하면 false. 고친 표시가 남아 저장하지 않은 레벨로 보인다.
static bool SaveModifiedTerrains(UWorld* World)
{
	if (!World || !World->GetPersistentLevel())
		return true;
	bool bAllSaved = true;
	for (AActor* Actor : World->GetPersistentLevel()->GetActors())
	{
		ALandscape* Terrain = Cast<ALandscape>(Actor);
		if (!Terrain || (!Terrain->AreHeightsModified() && !Terrain->IsSplatModified()))
			continue;
		FString Error;
		if (!Terrain->SaveHeightmapIfModified(Error))
		{
			HTR_LOG(Error, "Failed to save heightmap of {}: {}", Terrain->GetName(), Error);
			EditorDialogs::ShowMessage(EEditorDialogType::Error, "Save Failed", "Failed to save the landscape heightmap. See Output Log.");
			bAllSaved = false;
		}
		// Landscape Paint로 칠한 SplatMap
		if (!Terrain->SaveSplatMapIfModified(Error))
		{
			HTR_LOG(Error, "Failed to save splat map of {}: {}", Terrain->GetName(), Error);
			EditorDialogs::ShowMessage(EEditorDialogType::Error, "Save Failed", "Failed to save the landscape splat map. See Output Log.");
			bAllSaved = false;
		}
	}
	return bAllSaved;
}

bool FEditorFileUtils::SaveScene(UWorld* World)
{
	if (!World)
		return false;

	if (CurrentScenePath.empty())
	{
		return SaveSceneAs(World);
	}

	if (!FJsonArchive::SaveWorld(World, CurrentScenePath))
	{
		HTR_LOG(Error, "Failed to save scene: {}", CurrentScenePath);

		EditorDialogs::ShowMessage(EEditorDialogType::Error, "Save Failed",
			"Failed to save the level. Check the path and write permission.");
		return false;
	}
	HTR_LOG(Info, "Save Scene : {}", CurrentScenePath);
	return SaveModifiedTerrains(World);
}

bool FEditorFileUtils::SaveSceneAs(UWorld* World)
{
	if (!World)
		return false;

	FString FilePath = OpenSaveSceneDialog();

	if (FilePath.empty())
		return false;

	FilePath = std::filesystem::absolute(FilePath).lexically_normal().string();

	if (!FJsonArchive::SaveWorld(World, FilePath))
	{
		HTR_LOG(Error, "Failed to save scene: {}", FilePath);

		EditorDialogs::ShowMessage(EEditorDialogType::Error, "Save Failed",
			"Failed to save the level. Check the path and write permission.");

		return false;
	}

	CurrentScenePath = FilePath;

	HTR_LOG(Info, "Save Scene As : {}", CurrentScenePath);
	return SaveModifiedTerrains(World);
}

bool FEditorFileUtils::LoadScene(UWorld* World)
{
	if (!World)
		return false;

	const FString FilePath = OpenLoadSceneDialog();

	// 파일 선택 취소
	if (FilePath.empty())
		return false;

	return LoadSceneFromPath(World, FilePath);
}

bool FEditorFileUtils::LoadSceneFromPath(UWorld* World, const FString& Path)
{
	if (!World || Path.empty())
		return false;

	const FString FilePath = std::filesystem::absolute(Path).lexically_normal().string();

	if (!FJsonArchive::LoadWorld(World, FilePath))
		return false;
	// 에디터에서도 지형·NavMesh 오버레이가 보이려면 서브시스템이 레벨을 알아야 한다.
	World->NotifyLevelLoaded(FilePath);

	// 이제 이 파일이 현재 Scene
	CurrentScenePath = FilePath;

	HTR_LOG(Info, "Load Scene : {}", CurrentScenePath);

	return true;
}

FString FEditorFileUtils::OpenSaveSceneDialog()
{
	char FilePath[MAX_PATH] = {};

	OPENFILENAMEA ofn = {};
	ofn.lStructSize = sizeof(OPENFILENAMEA);
	ofn.hwndOwner = nullptr;
	ofn.lpstrFile = FilePath;
	ofn.nMaxFile = MAX_PATH;

	ofn.lpstrFilter = "Scene Files (*.scene)\0*.scene\0";
	ofn.lpstrDefExt = "scene";
	ofn.lpstrInitialDir = "Scene/";

	ofn.Flags =
		OFN_PATHMUSTEXIST |
		OFN_OVERWRITEPROMPT |
		OFN_NOCHANGEDIR;

	if (GetSaveFileNameA(&ofn))
	{
		return FString(FilePath);
	}

	return FString();
}

FString FEditorFileUtils::OpenLoadSceneDialog()
{
	char FilePath[MAX_PATH] = {};

	OPENFILENAMEA ofn = {};
	ofn.lStructSize = sizeof(OPENFILENAMEA);
	ofn.hwndOwner = nullptr;

	ofn.lpstrFile = FilePath;
	ofn.nMaxFile = MAX_PATH;

	ofn.lpstrFilter =
		"Scene Files (*.scene)\0*.scene\0"
		"All Files (*.*)\0*.*\0";

	ofn.lpstrDefExt = "scene";
	ofn.lpstrInitialDir = "Scene/";

	ofn.Flags =
		OFN_FILEMUSTEXIST |
		OFN_PATHMUSTEXIST |
		OFN_NOCHANGEDIR;

	if (GetOpenFileNameA(&ofn))
	{
		return FString(FilePath);
	}

	return FString();
}


