#pragma once

#include "Engine/World.h"

enum class EFbxImportMode : uint32;

class FEditorFileUtils
{
public:
	static bool NewScene(UWorld* World);
	static bool SaveScene(UWorld* World);
	static bool SaveSceneAs(UWorld* World);
	static bool LoadScene(UWorld* World);
	// 대화상자 없이 경로의 씬을 연다 (콘텐츠 드로어 더블클릭)
	static bool LoadSceneFromPath(UWorld* World, const FString& Path);
	static void ImportFbx(EFbxImportMode Mode);
	// 명령줄 -ImportFbx=<목록 파일>: 목록의 FBX를 대화상자 없이 차례로 임포트하고, 결과를 <목록 파일>.log에 쓴 뒤 에디터를 끈다.
	// 목록 한 줄: "skeletal|FBX 경로|스켈레톤 경로(비우면 자동)|inplace(선택)" 또는 "static|FBX 경로". '#'으로 시작하는 줄은 주석.
	// inplace: 애니메이션 루트 본의 수평 이동을 빼고 저장한다 (FFbxAnimationImportOptions::bInPlace)
	// 명령줄에 옵션이 없으면 false (에디터는 평소처럼 뜬다)
	static bool RunCommandLineImport();

	static FString CurrentScenePath;
private:
	static FString OpenSaveSceneDialog();
	static FString OpenLoadSceneDialog();

};

