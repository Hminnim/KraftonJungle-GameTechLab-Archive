#pragma once

#include <vector>

#include "Core/Types.h"
#include "Core/EngineString.h"
#include "Input/KeyCode.h"

// UE의 FKey에 해당한다. 키보드 / 마우스 버튼 / 게임패드 버튼 / 축을 하나의 코드로 다룬다.
// 0~255   : Win32 가상 키 코드(EKeyCode). 마우스 버튼도 VK_LBUTTON 등으로 이 범위에 있다.
// 256~271 : XInput 게임패드 디지털 버튼 (GamepadButtonBegin ~ AxisKeyBegin - 1)
// 272~    : 마우스/게임패드 축처럼 아날로그 값 또는 이동량을 갖는 키
struct FKey
{
	static constexpr int32 GamepadButtonBegin = 256;
	static constexpr int32 GamepadButtonCount = 16;
	static constexpr int32 AxisKeyBegin = GamepadButtonBegin + GamepadButtonCount;

	int32 Code = 0;

	constexpr FKey() = default;
	constexpr explicit FKey(int32 InCode) : Code(InCode) {}
	constexpr FKey(EKeyCode InKey) : Code(static_cast<int32>(InKey)) {}

	constexpr bool IsValid() const { return Code > 0; }
	constexpr bool IsGamepadButton() const { return Code >= GamepadButtonBegin && Code < AxisKeyBegin; }
	constexpr bool IsAxis() const { return Code >= AxisKeyBegin; }

	constexpr bool operator==(const FKey& Other) const { return Code == Other.Code; }
	constexpr bool operator!=(const FKey& Other) const { return Code != Other.Code; }
};

namespace EKeys
{
	inline constexpr FKey Invalid{};

	inline constexpr FKey LeftMouseButton{ EKeyCode::LButton };
	inline constexpr FKey RightMouseButton{ EKeyCode::RButton };
	inline constexpr FKey MiddleMouseButton{ EKeyCode::MButton };

	// XInput 게임패드 디지털 버튼 (순서는 EGamepadButton과 일치)
	inline constexpr FKey Gamepad_FaceButton_Bottom{ FKey::GamepadButtonBegin + 0 };
	inline constexpr FKey Gamepad_FaceButton_Right{ FKey::GamepadButtonBegin + 1 };
	inline constexpr FKey Gamepad_FaceButton_Left{ FKey::GamepadButtonBegin + 2 };
	inline constexpr FKey Gamepad_FaceButton_Top{ FKey::GamepadButtonBegin + 3 };
	inline constexpr FKey Gamepad_LeftShoulder{ FKey::GamepadButtonBegin + 4 };
	inline constexpr FKey Gamepad_RightShoulder{ FKey::GamepadButtonBegin + 5 };
	inline constexpr FKey Gamepad_Special_Left{ FKey::GamepadButtonBegin + 6 };
	inline constexpr FKey Gamepad_Special_Right{ FKey::GamepadButtonBegin + 7 };
	inline constexpr FKey Gamepad_LeftThumbstick{ FKey::GamepadButtonBegin + 8 };
	inline constexpr FKey Gamepad_RightThumbstick{ FKey::GamepadButtonBegin + 9 };
	inline constexpr FKey Gamepad_DPad_Up{ FKey::GamepadButtonBegin + 10 };
	inline constexpr FKey Gamepad_DPad_Down{ FKey::GamepadButtonBegin + 11 };
	inline constexpr FKey Gamepad_DPad_Left{ FKey::GamepadButtonBegin + 12 };
	inline constexpr FKey Gamepad_DPad_Right{ FKey::GamepadButtonBegin + 13 };
	inline constexpr FKey Gamepad_LeftTrigger{ FKey::GamepadButtonBegin + 14 };
	inline constexpr FKey Gamepad_RightTrigger{ FKey::GamepadButtonBegin + 15 };

	inline constexpr FKey MouseX{ FKey::AxisKeyBegin + 0 };
	inline constexpr FKey MouseY{ FKey::AxisKeyBegin + 1 };
	inline constexpr FKey MouseWheel{ FKey::AxisKeyBegin + 2 };
	inline constexpr FKey Gamepad_LeftX{ FKey::AxisKeyBegin + 3 };
	inline constexpr FKey Gamepad_LeftY{ FKey::AxisKeyBegin + 4 };
	inline constexpr FKey Gamepad_RightX{ FKey::AxisKeyBegin + 5 };
	inline constexpr FKey Gamepad_RightY{ FKey::AxisKeyBegin + 6 };
	inline constexpr FKey Gamepad_LeftTriggerAxis{ FKey::AxisKeyBegin + 7 };
	inline constexpr FKey Gamepad_RightTriggerAxis{ FKey::AxisKeyBegin + 8 };

	// 원시 입력 버퍼 크기 (키 256 + 패드 버튼 16 + 축 9)
	inline constexpr int32 NumKeys = FKey::AxisKeyBegin + 9;
}

// 에셋(JSON)에서 쓰는 키 이름 <-> FKey. 대소문자를 구분하지 않는다.
// 예: "W", "1", "Space", "LeftShift", "F5", "NumPad3", "LeftMouseButton", "MouseX"
namespace FInputKeyNames
{
	FKey FromString(const FString& Name);
	// 표에 없는 코드는 "Key_0x41"처럼 16진수로 돌려준다 (FromString이 다시 읽을 수 있다)
	FString ToString(FKey Key);
	// 에디터 키 선택 목록용. 영문, 숫자, F1~F12, 넘패드, 이름 있는 키, 마우스 순
	const std::vector<FKey>& GetAllKeys();
}
