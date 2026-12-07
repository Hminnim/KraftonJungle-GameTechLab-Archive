#pragma once

#include "KeyCode.h"
#include "MouseButton.h"
#include "Core/Types.h"

enum class EGameInputAxis : uint8
{
    MouseX,
    MouseY,
    MouseWheel,
    GamepadLeftX,
    GamepadLeftY,
    GamepadRightX,
    GamepadRightY,
    GamepadLeftTrigger,
    GamepadRightTrigger
};

enum class EGamepadButton : uint8
{
    A = 0,
    B,
    X,
    Y,
    LeftShoulder,
    RightShoulder,
    Back,
    Start,
    LeftThumb,
    RightThumb,
    DPadUp,
    DPadDown,
    DPadLeft,
    DPadRight,
    LeftTrigger,
    RightTrigger,
    Count
};

class FInputSystem
{
public:
    static bool IsKeyPressed(EKeyCode KeyCode);
    static bool IsKeyReleased(EKeyCode KeyCode);
    static bool IsKeyDown(EKeyCode KeyCode);

    static bool IsMouseDown(EMouseButton MouseButton);
    static bool IsMousePressed(EMouseButton MouseButton);
    static bool IsMouseReleased(EMouseButton MouseButton);

    static bool IsGamepadConnected();
    static bool IsUsingGamepad();
    static bool IsGamepadButtonDown(EGamepadButton Button);
    static bool IsGamepadButtonPressed(EGamepadButton Button);
    static bool IsGamepadButtonReleased(EGamepadButton Button);
    static float GetGamepadAxis(EGameInputAxis Axis);
    static void SetGamepadVibration(float LeftMotor, float RightMotor);

    static constexpr int32 GamepadButtonToKeyCode(EGamepadButton Button)
    {
        return 256 + static_cast<int32>(Button);
    }

    static void UpdateInputStates();
    static void ClearAllStates();
    static void SyncMousePosition(int32 x, int32 y);
    static void OnKeyUp(int VirtualKey);
    static void OnMouseUp(EMouseButton MouseButton);
    static void OnKeyDown(int VirtualKey);
    static void OnMouseDown(EMouseButton MouseButton);
    static void OnMouseMove(int32 x, int32 y);
    static void OnMouseWheelDelta(int32 Wheel);

    // EMouseButton -> Win32 가상 키 코드 (VK_LBUTTON, VK_RBUTTON, VK_MBUTTON, VK_XBUTTON1, VK_XBUTTON2)
    static constexpr int32 MouseButtonToVirtualKey(EMouseButton Button)
    {
        constexpr int32 Table[] = { 0x01, 0x02, 0x04, 0x05, 0x06 };
        return Table[static_cast<int>(Button)];
    }
    static constexpr bool IsMouseVirtualKey(int32 Code)
    {
        return Code == 0x01 || Code == 0x02 || Code == 0x04 || Code == 0x05 || Code == 0x06;
    }

    static inline int32 GetMouseX() { return MouseX; }
    static inline int32 GetMouseY() { return MouseY; }

    static inline int32 GetMouseDeltaX() { return DeltaX; }
    static inline int32 GetMouseDeltaY() { return DeltaY; }

    static inline int32 GetWheelDelta() 
    { 
        int32 Delta = WheelDelta;
        WheelDelta = 0;
        return Delta;
    }

private:
    FInputSystem() = delete;

    static void PollGamepad();

    static inline bool bMouseStates[5] = {};
    static inline bool bPrevMouseStates[5] = {};

    static inline bool bKeyStates[256] = {};
    static inline bool bPrevKeyStates[256] = {};

    static constexpr int32 GamepadButtonCount = static_cast<int32>(EGamepadButton::Count);
    static inline bool bGamepadStates[GamepadButtonCount] = {};
    static inline bool bPrevGamepadStates[GamepadButtonCount] = {};
    static inline float GamepadAxes[6] = {};
    static inline bool bGamepadConnected = false;
    static inline bool bLastInputWasGamepad = false;
    static inline int32 ActiveGamepadIndex = -1;
    static inline uint32 GamepadScanCooldown = 0;

    static inline int32 MouseX = 0, MouseY = 0;
    static inline int32 PrevMouseX = 0, PrevMouseY = 0;
    static inline int32 DeltaX = 0, DeltaY = 0;

    static inline int32 WheelDelta = 0;
};
