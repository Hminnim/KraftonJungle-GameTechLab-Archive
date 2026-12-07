#include "EnginePCH.h"
#include "InputSystem.h"

#include <Windows.h>
#include <Xinput.h>
#include <algorithm>
#include <cmath>
#include <cstring>

namespace
{
    using XInputGetStateFn = DWORD(WINAPI*)(DWORD, XINPUT_STATE*);
    using XInputSetStateFn = DWORD(WINAPI*)(DWORD, XINPUT_VIBRATION*);

    struct FXInputApi
    {
        HMODULE Module = nullptr;
        XInputGetStateFn GetState = nullptr;
        XInputSetStateFn SetState = nullptr;
        bool bInitialized = false;

        void EnsureLoaded()
        {
            if (bInitialized) return;
            bInitialized = true;
            Module = ::LoadLibraryW(L"xinput1_4.dll");
            if (!Module) Module = ::LoadLibraryW(L"xinput9_1_0.dll");
            if (!Module) Module = ::LoadLibraryW(L"xinput1_3.dll");
            if (Module)
            {
                GetState = reinterpret_cast<XInputGetStateFn>(::GetProcAddress(Module, "XInputGetState"));
                SetState = reinterpret_cast<XInputSetStateFn>(::GetProcAddress(Module, "XInputSetState"));
            }
        }
    };

    FXInputApi& GetXInput()
    {
        static FXInputApi Api;
        Api.EnsureLoaded();
        return Api;
    }

    void ApplyRadialDeadzone(SHORT RawX, SHORT RawY, float Deadzone, float& OutX, float& OutY)
    {
        const float NX = std::clamp(static_cast<float>(RawX) / 32767.0f, -1.0f, 1.0f);
        const float NY = std::clamp(static_cast<float>(RawY) / 32767.0f, -1.0f, 1.0f);
        const float Mag = std::sqrt(NX * NX + NY * NY);
        if (Mag <= Deadzone || Mag <= 1e-5f)
        {
            OutX = 0.0f;
            OutY = 0.0f;
            return;
        }
        const float Scaled = std::clamp((Mag - Deadzone) / (1.0f - Deadzone), 0.0f, 1.0f);
        const float InvMag = Scaled / Mag;
        OutX = NX * InvMag;
        OutY = NY * InvMag;
    }

    float NormalizeTrigger(BYTE Raw)
    {
        constexpr float Threshold = static_cast<float>(XINPUT_GAMEPAD_TRIGGER_THRESHOLD);
        if (static_cast<float>(Raw) <= Threshold) return 0.0f;
        return std::clamp((static_cast<float>(Raw) - Threshold) / (255.0f - Threshold), 0.0f, 1.0f);
    }
}

bool FInputSystem::IsGamepadConnected()
{
    return bGamepadConnected;
}

bool FInputSystem::IsUsingGamepad()
{
    return bGamepadConnected && bLastInputWasGamepad;
}

bool FInputSystem::IsGamepadButtonDown(EGamepadButton Button)
{
    const int32 Index = static_cast<int32>(Button);
    if (Index < 0 || Index >= GamepadButtonCount) return false;
    return bGamepadStates[Index];
}

bool FInputSystem::IsGamepadButtonPressed(EGamepadButton Button)
{
    const int32 Index = static_cast<int32>(Button);
    if (Index < 0 || Index >= GamepadButtonCount) return false;
    return bGamepadStates[Index] && !bPrevGamepadStates[Index];
}

bool FInputSystem::IsGamepadButtonReleased(EGamepadButton Button)
{
    const int32 Index = static_cast<int32>(Button);
    if (Index < 0 || Index >= GamepadButtonCount) return false;
    return !bGamepadStates[Index] && bPrevGamepadStates[Index];
}

float FInputSystem::GetGamepadAxis(EGameInputAxis Axis)
{
    switch (Axis)
    {
    case EGameInputAxis::GamepadLeftX:        return GamepadAxes[0];
    case EGameInputAxis::GamepadLeftY:        return GamepadAxes[1];
    case EGameInputAxis::GamepadRightX:       return GamepadAxes[2];
    case EGameInputAxis::GamepadRightY:       return GamepadAxes[3];
    case EGameInputAxis::GamepadLeftTrigger:  return GamepadAxes[4];
    case EGameInputAxis::GamepadRightTrigger: return GamepadAxes[5];
    default:                                  return 0.0f;
    }
}

void FInputSystem::SetGamepadVibration(float LeftMotor, float RightMotor)
{
    if (!bGamepadConnected || ActiveGamepadIndex < 0) return;
    FXInputApi& XInput = GetXInput();
    if (!XInput.SetState) return;

    XINPUT_VIBRATION Vib{};
    Vib.wLeftMotorSpeed = static_cast<WORD>(std::clamp(LeftMotor, 0.0f, 1.0f) * 65535.0f);
    Vib.wRightMotorSpeed = static_cast<WORD>(std::clamp(RightMotor, 0.0f, 1.0f) * 65535.0f);
    XInput.SetState(static_cast<DWORD>(ActiveGamepadIndex), &Vib);
}

void FInputSystem::PollGamepad()
{
    FXInputApi& XInput = GetXInput();
    if (!XInput.GetState)
    {
        bGamepadConnected = false;
        ActiveGamepadIndex = -1;
        return;
    }

    XINPUT_STATE State{};
    bool bFound = false;

    if (ActiveGamepadIndex >= 0 && ActiveGamepadIndex < XUSER_MAX_COUNT)
    {
        if (XInput.GetState(static_cast<DWORD>(ActiveGamepadIndex), &State) == ERROR_SUCCESS)
        {
            bFound = true;
        }
        else
        {
            ActiveGamepadIndex = -1;
            GamepadScanCooldown = 0;
        }
    }

    if (!bFound)
    {
        if (GamepadScanCooldown > 0)
        {
            --GamepadScanCooldown;
        }
        else
        {
            for (DWORD i = 0; i < XUSER_MAX_COUNT; ++i)
            {
                if (XInput.GetState(i, &State) == ERROR_SUCCESS)
                {
                    ActiveGamepadIndex = static_cast<int32>(i);
                    bFound = true;
                    break;
                }
            }
            if (!bFound)
            {
                GamepadScanCooldown = 60;
            }
        }
    }

    bGamepadConnected = bFound;
    if (!bFound)
    {
        std::memset(bGamepadStates, 0, sizeof(bGamepadStates));
        std::memset(GamepadAxes, 0, sizeof(GamepadAxes));
        return;
    }

    const XINPUT_GAMEPAD& Pad = State.Gamepad;
    const WORD Buttons = Pad.wButtons;

    float LX = 0.0f, LY = 0.0f, RX = 0.0f, RY = 0.0f;
    ApplyRadialDeadzone(Pad.sThumbLX, Pad.sThumbLY, 0.22f, LX, LY);
    ApplyRadialDeadzone(Pad.sThumbRX, Pad.sThumbRY, 0.22f, RX, RY);
    const float LT = NormalizeTrigger(Pad.bLeftTrigger);
    const float RT = NormalizeTrigger(Pad.bRightTrigger);

    GamepadAxes[0] = LX;
    GamepadAxes[1] = LY;
    GamepadAxes[2] = RX;
    GamepadAxes[3] = RY;
    GamepadAxes[4] = LT;
    GamepadAxes[5] = RT;

    bGamepadStates[static_cast<int32>(EGamepadButton::A)]             = (Buttons & XINPUT_GAMEPAD_A) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::B)]             = (Buttons & XINPUT_GAMEPAD_B) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::X)]             = (Buttons & XINPUT_GAMEPAD_X) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::Y)]             = (Buttons & XINPUT_GAMEPAD_Y) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::LeftShoulder)]  = (Buttons & XINPUT_GAMEPAD_LEFT_SHOULDER) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::RightShoulder)] = (Buttons & XINPUT_GAMEPAD_RIGHT_SHOULDER) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::Back)]          = (Buttons & XINPUT_GAMEPAD_BACK) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::Start)]         = (Buttons & XINPUT_GAMEPAD_START) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::LeftThumb)]     = (Buttons & XINPUT_GAMEPAD_LEFT_THUMB) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::RightThumb)]    = (Buttons & XINPUT_GAMEPAD_RIGHT_THUMB) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::DPadUp)]        = (Buttons & XINPUT_GAMEPAD_DPAD_UP) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::DPadDown)]      = (Buttons & XINPUT_GAMEPAD_DPAD_DOWN) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::DPadLeft)]      = (Buttons & XINPUT_GAMEPAD_DPAD_LEFT) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::DPadRight)]     = (Buttons & XINPUT_GAMEPAD_DPAD_RIGHT) != 0;
    bGamepadStates[static_cast<int32>(EGamepadButton::LeftTrigger)]   = LT >= 0.5f;
    bGamepadStates[static_cast<int32>(EGamepadButton::RightTrigger)]  = RT >= 0.5f;

    const bool bAnyActivity = (Buttons != 0)
        || std::abs(LX) > 0.25f || std::abs(LY) > 0.25f
        || std::abs(RX) > 0.25f || std::abs(RY) > 0.25f
        || LT > 0.25f || RT > 0.25f;
    if (bAnyActivity)
    {
        bLastInputWasGamepad = true;
    }
}

bool FInputSystem::IsMouseDown(EMouseButton MouseCode)
{
    return bMouseStates[static_cast<int>(MouseCode)];
}

bool FInputSystem::IsMousePressed(EMouseButton MouseCode)
{
    unsigned int Index = static_cast<unsigned int>(MouseCode);
    return bMouseStates[Index] && !bPrevMouseStates[Index];
}

bool FInputSystem::IsMouseReleased(EMouseButton MouseCode)
{
    unsigned int Index = static_cast<unsigned int>(MouseCode);
    return !bMouseStates[Index] && bPrevMouseStates[Index];
}

bool FInputSystem::IsKeyDown(EKeyCode KeyCode)
{
    return bKeyStates[static_cast<int>(KeyCode)];
}

bool FInputSystem::IsKeyPressed(EKeyCode KeyCode)
{
    unsigned int Index = static_cast<unsigned int>(KeyCode);
    return bKeyStates[Index] && !bPrevKeyStates[Index];
}

bool FInputSystem::IsKeyReleased(EKeyCode KeyCode)
{
    unsigned int Index = static_cast<unsigned int>(KeyCode);
    return !bKeyStates[Index] && bPrevKeyStates[Index];
}

void FInputSystem::OnKeyUp(int VirtualKey)
{
    if (VirtualKey < 256)
    {
        bKeyStates[VirtualKey] = false;
    }
}

void FInputSystem::OnMouseUp(EMouseButton MouseButton)
{
    unsigned int Index = static_cast<int>(MouseButton);
    if (Index < 5)
    {
        bMouseStates[Index] = false;
    }
}


void FInputSystem::OnKeyDown(int VirtualKey)
{
    if (VirtualKey < 256)
    {
        bKeyStates[VirtualKey] = true;
        bLastInputWasGamepad = false;
    }
}

void FInputSystem::OnMouseDown(EMouseButton MouseButton)
{
    unsigned int Index = static_cast<int>(MouseButton);
    if (Index < 5)
    {
        bMouseStates[Index] = true;
        bLastInputWasGamepad = false;
        if (MouseButton == EMouseButton::Right)
        {
            // 같은 메시지 큐에서 우클릭보다 먼저 들어온 이동을 카메라 캡처에 사용하지 않는다.
            DeltaX = 0;
            DeltaY = 0;
            PrevMouseX = MouseX;
            PrevMouseY = MouseY;
        }
    }
}

void FInputSystem::OnMouseMove(int32 x, int32 y)
{
    // BeginFrame에서 초기화한 뒤 이번 메시지 큐에 들어온 이동량만 누적한다.
    // 여러 WM_MOUSEMOVE가 한 프레임에 처리돼도 첫 위치와 마지막 위치 사이의 실제 델타가 남는다.
    const int32 DX = x - MouseX;
    const int32 DY = y - MouseY;
    DeltaX += DX;
    DeltaY += DY;
    if (std::abs(DX) > 2 || std::abs(DY) > 2)
    {
        bLastInputWasGamepad = false;
    }

    PrevMouseX = MouseX;
    PrevMouseY = MouseY;
    MouseX = x;
    MouseY = y;
}

void FInputSystem::OnMouseWheelDelta(int32 Wheel)
{
    WheelDelta = Wheel;
}

void FInputSystem::SyncMousePosition(int32 x, int32 y)
{
    // 커서가 창 밖에서 움직인 뒤 돌아왔을 때 델타가 한 번 크게 튀는 것을 막는다.
    MouseX = PrevMouseX = x;
    MouseY = PrevMouseY = y;

    DeltaX = 0;
    DeltaY = 0;
}

void FInputSystem::ClearAllStates()
{
    // 포커스를 잃으면 WM_KEYUP / WM_*BUTTONUP 이 이 창으로 오지 않는다.
    // 현재 상태만 비워서 다음 UpdateInputStates 에서 Released 가 한 번 발생하도록 한다.
    std::memset(bKeyStates, 0, sizeof(bKeyStates));
    std::memset(bMouseStates, 0, sizeof(bMouseStates));
    std::memset(bGamepadStates, 0, sizeof(bGamepadStates));
    std::memset(GamepadAxes, 0, sizeof(GamepadAxes));
    SetGamepadVibration(0.0f, 0.0f);

    WheelDelta = 0;
    DeltaX = 0;
    DeltaY = 0;
}

void FInputSystem::UpdateInputStates()
{
    std::memcpy(bPrevKeyStates, bKeyStates, sizeof(bKeyStates));
    std::memcpy(bPrevMouseStates, bMouseStates, sizeof(bMouseStates));
    std::memcpy(bPrevGamepadStates, bGamepadStates, sizeof(bGamepadStates));

    PollGamepad();

    // ProcessMessage가 이 호출 뒤에 실행되므로 여기서는 이전 프레임 델타만 비운다.
    // 현재 프레임 델타는 OnMouseMove가 메시지를 처리하면서 누적한다.
    DeltaX = 0;
    DeltaY = 0;
    PrevMouseX = MouseX;
    PrevMouseY = MouseY;
}

