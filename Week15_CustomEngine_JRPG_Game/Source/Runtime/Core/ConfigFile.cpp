#include "EnginePCH.h"
#include "ConfigFile.h"

#include <filesystem>
#include <fstream>
#include <iterator>

namespace
{
	// 앞뒤 공백과 CRLF 파일의 \r을 지운다.
	FString Trim(const FString& Text)
	{
		const size_t First = Text.find_first_not_of(" \t\r");
		if (First == FString::npos) return {};
		const size_t Last = Text.find_last_not_of(" \t\r");
		return Text.substr(First, Last - First + 1);
	}
}


bool FConfigFile::Load(const FString& Path)
{
	std::ifstream File(Path);
	if (!File) return false;

	Sections.Reset();
	FString Section;
	FString Line;
	bool bFirstLine = true;
	while (std::getline(File, Line))
	{
		// UTF-8 로 저장될 경우 붙여지는 BOM(Byte Order Mark)를 제거한다.
		if (bFirstLine && Line.rfind("\xEF\xBB\xBF", 0) == 0) Line.erase(0, 3);
		bFirstLine = false;

		Line = Trim(Line);
		if (Line.empty() || Line[0] == ';' || Line[0] == '#') continue;

		if (Line.front() == '[' && Line.back() == ']')
		{
			Section = Trim(Line.substr(1, Line.size() - 2));
			continue;
		}

		const size_t Equal = Line.find('=');
		if (Equal == FString::npos) continue;
		// Add는 같은 키가 이미 있으면 값을 덮어쓴다.
		Sections.FindOrAdd(Section).Add(Trim(Line.substr(0, Equal)), Trim(Line.substr(Equal + 1)));
	}
	return true;
}

bool FConfigFile::SaveValue(const FString& Path, const FString& Section, const FString& Key, const FString& Value)
{
	// 줄 끝 문자까지 그대로 보존하려고 바이너리로 읽고 쓴다.
	FString Text;
	if (std::ifstream In(Path, std::ios::binary); In)
	{
		Text.assign(std::istreambuf_iterator<char>(In), std::istreambuf_iterator<char>());
		if (In.bad()) return false;
	}
	else if (std::error_code Error; std::filesystem::exists(Path, Error) || Error)
	{
		// 파일은 있는데 읽지 못했다. 새 파일로 덮어쓰면 다른 설정이 사라진다.
		return false;
	}

	const FString NewLine = Text.empty() || Text.find("\r\n") != FString::npos ? "\r\n" : "\n";
	const FString Entry = Key + "=" + Value;

	// 고칠 줄의 범위와, 키가 없을 때 새 줄을 넣을 자리(섹션의 마지막 내용 줄 끝)를 찾는다.
	size_t ReplaceBegin = FString::npos;
	size_t ReplaceEnd = FString::npos;
	size_t InsertAt = FString::npos;
	FString CurrentSection;
	for (size_t Begin = 0; Begin < Text.size();)
	{
		const size_t LineFeed = Text.find('\n', Begin);
		size_t End = LineFeed == FString::npos ? Text.size() : LineFeed;
		const size_t Next = LineFeed == FString::npos ? Text.size() : LineFeed + 1;
		if (End > Begin && Text[End - 1] == '\r') --End;
		if (Begin == 0 && Text.rfind("\xEF\xBB\xBF", 0) == 0) Begin = 3;

		const FString Line = Trim(Text.substr(Begin, End - Begin));
		if (!Line.empty() && Line.front() == '[' && Line.back() == ']')
			CurrentSection = Trim(Line.substr(1, Line.size() - 2));

		if (!Line.empty() && CurrentSection == Section)
		{
			// 다음 섹션 바로 위의 주석은 그 섹션의 설명이므로 주석 뒤에는 넣지 않는다.
			const bool bComment = Line[0] == ';' || Line[0] == '#';
			if (!bComment) InsertAt = End;
			// 같은 키가 여러 번 나오면 Load처럼 마지막 줄이 유효하다.
			const size_t Equal = Line.find('=');
			if (!bComment && Equal != FString::npos && Trim(Line.substr(0, Equal)) == Key)
			{
				ReplaceBegin = Begin;
				ReplaceEnd = End;
			}
		}
		Begin = Next;
	}

	if (ReplaceBegin != FString::npos)
	{
		Text.replace(ReplaceBegin, ReplaceEnd - ReplaceBegin, Entry);
	}
	else if (InsertAt != FString::npos)
	{
		Text.insert(InsertAt, NewLine + Entry);
	}
	else
	{
		if (!Text.empty())
		{
			if (Text.back() != '\n') Text += NewLine;
			Text += NewLine;
		}
		Text += "[" + Section + "]" + NewLine + Entry + NewLine;
	}

	if (const std::filesystem::path Folder = std::filesystem::path(Path).parent_path(); !Folder.empty())
	{
		std::error_code Error;
		std::filesystem::create_directories(Folder, Error);
	}
	std::ofstream Out(Path, std::ios::binary | std::ios::trunc);
	if (!Out) return false;
	Out.write(Text.data(), static_cast<std::streamsize>(Text.size()));
	Out.close();
	return !Out.fail();
}

const FString* FConfigFile::Find(const FString& Section, const FString& Key) const
{
	const TMap<FString, FString>* Keys = Sections.Find(Section);
	return Keys ? Keys->Find(Key) : nullptr;
}

FString FConfigFile::GetString(const FString& Section, const FString& Key, const FString& Default) const
{
	const FString* Value = Find(Section, Key);
	return Value ? *Value : Default;
}

int32 FConfigFile::GetInt(const FString& Section, const FString& Key, int32 Default) const
{
	const FString* Value = Find(Section, Key);
	if (!Value || Value->empty()) return Default;
	int32 Result = 0;
	const char* End = Value->data() + Value->size();
	const auto [Ptr, Error] = std::from_chars(Value->data(), End, Result);
	// "12abc"처럼 뒤에 다른 글자가 붙어 있으면 잘못된 값으로 본다.
	return Error == std::errc() && Ptr == End ? Result : Default;
}

bool FConfigFile::GetBool(const FString& Section, const FString& Key, bool Default) const
{
	const FString* Value = Find(Section, Key);
	if (!Value) return Default;
	if (*Value == "1" || *Value == "true" || *Value == "True") return true;
	if (*Value == "0" || *Value == "false" || *Value == "False") return false;
	return Default;
}
