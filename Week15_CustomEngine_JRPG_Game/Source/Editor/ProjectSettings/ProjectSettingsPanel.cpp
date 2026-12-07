#include "EnginePCH.h"
#include "Editor/ProjectSettings/ProjectSettingsPanel.h"

#include <algorithm>
#include <filesystem>

#include "Core/ConfigFile.h"
#include "Core/EngineLog.h"
#include "Core/Misc/Paths.h"
#include "Editor/EditorUI/EditorDialogs.h"
#include "Editor/EditorUI/EditorIcons.h"
#include "Editor/EditorUI/EditorStyle.h"
#include "Engine/GameSettings.h"

namespace
{
	constexpr const char* ConfigPath = "Config/DefaultGame.ini";
	constexpr const char* GameSection = "Game";
	constexpr const char* EditorStartupMapKey = "EditorStartupMap";
	constexpr const char* GameDefaultMapKey = "GameDefaultMap";

	bool MapExists(const FString& Path)
	{
		std::error_code Error;
		return !Path.empty() && std::filesystem::is_regular_file(FPaths::FromUtf8(Path), Error);
	}

	// Content 아래의 모든 .scene. ini에 저장하는 형식("Content/Scenes/A.scene")으로 돌려준다.
	TArray<FString> FindScenePaths()
	{
		namespace fs = std::filesystem;
		TArray<FString> Result;
		std::error_code Error;
		for (fs::recursive_directory_iterator It(FPaths::ProjectContentDir(), Error), End; !Error && It != End; It.increment(Error))
		{
			std::error_code TypeError;
			if (It->path().extension() == L".scene" && It->is_regular_file(TypeError))
				Result.Add(FPaths::ToUtf8(It->path().lexically_normal()));
		}
		std::sort(Result.begin(), Result.end());
		return Result;
	}
}

FString FProjectSettingsPanel::GetEditorStartupMap()
{
	FConfigFile Config;
	Config.Load(ConfigPath);
	return Config.GetString(GameSection, EditorStartupMapKey, "");
}

bool FProjectSettingsPanel::Init()
{
	// UE처럼 Edit 메뉴에서 열 때만 보인다.
	SetOpen(false);
	return true;
}

void FProjectSettingsPanel::Focus()
{
	SetOpen(true);
	bFocusRequested = true;
}

void FProjectSettingsPanel::LoadFromConfig()
{
	FConfigFile Config;
	Config.Load(ConfigPath);
	EditorStartupMap = Config.GetString(GameSection, EditorStartupMapKey, "");
	// 항목이 없을 때 게임이 실제로 여는 맵을 보여 준다.
	GameDefaultMap = Config.GetString(GameSection, GameDefaultMapKey, FGameSettings().StartupMap);
}

void FProjectSettingsPanel::OnRender()
{
	const ImGuiViewport* Viewport = ImGui::GetMainViewport();
	ImGui::SetNextWindowSize(ImVec2(EditorStyle::Scale(900.0f), EditorStyle::Scale(520.0f)), ImGuiCond_FirstUseEver);
	ImGui::SetNextWindowPos(Viewport->GetCenter(), ImGuiCond_FirstUseEver, ImVec2(0.5f, 0.5f));
	if (bFocusRequested)
	{
		ImGui::SetNextWindowFocus();
		bFocusRequested = false;
	}

	const bool bVisible = EditorPanelUI::BeginPanel(GetPanelName(), GetOpenFlag());

	// 창 밖에서 ini가 바뀔 수 있다 (직접 편집, 콘텐츠 드로어의 씬 이름 바꾸기). 창으로 돌아올 때 다시 읽는다.
	const bool bFocused = ImGui::IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows);
	if (ImGui::IsWindowAppearing() || (bFocused && !bWasFocused))
		LoadFromConfig();
	bWasFocused = bFocused;

	if (bVisible)
	{
		if (ImGui::BeginChild("##Categories", ImVec2(EditorStyle::Scale(200.0f), 0.0f), ImGuiChildFlags_Borders))
		{
			ImGui::SeparatorText("PROJECT");
			ImGui::Selectable("Maps & Modes", true);
		}
		ImGui::EndChild();
		ImGui::SameLine();
		if (ImGui::BeginChild("##Values"))
			DrawMapsAndModes();
		ImGui::EndChild();
	}
	ImGui::End();
}

void FProjectSettingsPanel::DrawMapsAndModes()
{
	ImGui::PushFont(nullptr, ImGui::GetStyle().FontSizeBase * 1.4f);
	ImGui::TextUnformatted("Project - Maps & Modes");
	ImGui::PopFont();
	ImGui::TextDisabled("Default maps and other map related settings.");
	ImGui::TextDisabled("These settings are saved in %s.", ConfigPath);
	ImGui::Spacing();

	if (!ImGui::CollapsingHeader("Default Maps", ImGuiTreeNodeFlags_DefaultOpen))
		return;
	if (!ImGui::BeginTable("##DefaultMaps", 2, ImGuiTableFlags_SizingStretchProp | ImGuiTableFlags_PadOuterX))
		return;
	ImGui::TableSetupColumn("Name", ImGuiTableColumnFlags_WidthStretch, 0.4f);
	ImGui::TableSetupColumn("Value", ImGuiTableColumnFlags_WidthStretch, 0.6f);
	DrawMapRow("Editor Startup Map", "Level opened when the editor starts.\nNone starts with an empty level.",
		EditorStartupMapKey, EditorStartupMap, true);
	// 게임은 시작 맵이 없으면 실행되지 않으므로 None을 고를 수 없다.
	DrawMapRow("Game Default Map", "Level opened when the game (HitoriGame.exe) starts.\nPlay in editor uses the level that is open.",
		GameDefaultMapKey, GameDefaultMap, false);
	ImGui::EndTable();
}

void FProjectSettingsPanel::DrawMapRow(const char* Label, const char* Tooltip, const char* ConfigKey, FString& MapPath, bool bAllowNone)
{
	ImGui::PushID(ConfigKey);
	ImGui::TableNextRow();
	ImGui::TableSetColumnIndex(0);
	ImGui::AlignTextToFramePadding();
	ImGui::TextUnformatted(Label);
	ImGui::SetItemTooltip("%s", Tooltip);
	ImGui::TableSetColumnIndex(1);

	const bool bExists = MapExists(MapPath);
	FString Preview = "None";
	if (!MapPath.empty())
		Preview = FPaths::ToUtf8(FPaths::FromUtf8(MapPath).stem()) + (bExists ? "" : " (Missing)");

	const float ButtonWidth = ImGui::GetFrameHeight();
	const float Gap = EditorStyle::Scale(4.0f);
	TOptional<FString> Selected;
	ImGui::SetNextItemWidth(ImGui::GetContentRegionAvail().x - ButtonWidth - Gap);
	const bool bComboOpen = ImGui::BeginCombo("##Map", Preview.c_str(), ImGuiComboFlags_HeightLarge);
	if (bComboOpen)
	{
		if (ImGui::IsWindowAppearing())
			ScenePaths = FindScenePaths();
		if (bAllowNone)
		{
			if (ImGui::Selectable("None", MapPath.empty()))
				Selected = FString();
			ImGui::Separator();
		}
		// 폴더가 달라도 이름이 같을 수 있어 경로를 함께 보여 준다.
		for (const FString& Path : ScenePaths)
		{
			const bool bSelected = Path == MapPath;
			if (ImGui::Selectable(Path.c_str(), bSelected))
				Selected = Path;
			if (bSelected && ImGui::IsWindowAppearing())
				ImGui::SetScrollHereY();
		}
		ImGui::EndCombo();
	}
	else if (!MapPath.empty())
	{
		ImGui::SetItemTooltip("%s", MapPath.c_str());
	}

	ImGui::SameLine(0.0f, Gap);
	ImGui::BeginDisabled(!bExists || !BrowseToFileCallback);
	if (EditorIcons::Button("##Browse", EEditorIcon::BrowseContent, ImGui::GetColorU32(ImGuiCol_Text, 0.8f),
		nullptr, false, false, ButtonWidth))
		BrowseToFileCallback(MapPath);
	ImGui::EndDisabled();
	ImGui::SetItemTooltip("Browse to this level in the Content Drawer");
	ImGui::PopID();

	if (!Selected || *Selected == MapPath)
		return;
	if (FConfigFile::SaveValue(ConfigPath, GameSection, ConfigKey, *Selected))
	{
		MapPath = *Selected;
		HTR_LOG(Info, "Project Settings: {} = {}", ConfigKey, MapPath.empty() ? FString("None") : MapPath);
	}
	else
	{
		HTR_LOG(Error, "Failed to save {} to {}", ConfigKey, ConfigPath);
		EditorDialogs::ShowMessage(EEditorDialogType::Error, "Save Failed",
			FString("Failed to write ") + ConfigPath + ". Check that the file is not read-only.");
	}
}
