#pragma once

#include <functional>

#include "Containers/Array.h"
#include "Core/EngineString.h"
#include "Editor/EditorUI/EditorPanel.h"

// UE5 Project Settings 창 (Edit > Project Settings...). 왼쪽에서 분류를 고르고 오른쪽에서 값을 고친다.
// 값은 프로젝트의 Config/DefaultGame.ini에 바로 저장된다. 지금은 Maps & Modes의 Default Maps만 있다.
class FProjectSettingsPanel : public IEditorPanel
{
public:
	bool Init() override;
	void Tick(float DeltaTime) override {}
	void OnRender() override;
	const char* GetPanelName() const override { return "Project Settings"; }

	// 창을 열고 앞으로 가져온다.
	void Focus();
	// 맵 옆의 Browse 버튼이 콘텐츠 드로어에서 그 파일을 보여 줄 때 부른다.
	void SetBrowseToFileCallback(std::function<void(const FString&)> InCallback) { BrowseToFileCallback = std::move(InCallback); }

	// 에디터를 켤 때 열 맵 (UE의 EditorStartupMap). 비어 있으면 빈 레벨로 시작한다.
	static FString GetEditorStartupMap();

private:
	void LoadFromConfig();
	void DrawMapsAndModes();
	// 프로젝트의 씬 중에서 고르는 한 줄. 바꾸면 ConfigKey에 저장한다.
	void DrawMapRow(const char* Label, const char* Tooltip, const char* ConfigKey, FString& MapPath, bool bAllowNone);

	FString EditorStartupMap;
	FString GameDefaultMap;
	TArray<FString> ScenePaths;   // 콤보를 열 때마다 다시 찾는다
	std::function<void(const FString&)> BrowseToFileCallback;
	bool bFocusRequested = false;
	bool bWasFocused = false;
};
