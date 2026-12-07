// sfxconv — 효과음/BGM을 엔진이 바로 읽는 16비트 PCM WAV로 변환한다 (AUDIO-04).
// 엔진(miniaudio, Source/ThirdParty/miniaudio)이 읽는 wav/mp3/flac을 디코드해서 자르기·페이드·정규화 후 저장.
// OGG Vorbis는 stb_vorbis.c가 같은 폴더에 있으면(SFXCONV_VORBIS) 함께 읽는다.
//
// 사용: sfxconv <입력> <출력.wav> [옵션]
//   --info             길이·채널·샘플레이트만 출력
//   --rate N           출력 샘플레이트 (기본 44100)
//   --mono             모노로 합친다 (효과음 기본 권장)
//   --start S          S초부터
//   --max S            최대 S초까지만
//   --fade-in S / --fade-out S
//   --trim             앞뒤 무음(-50dBFS 이하) 제거
//   --peak DB          최대 피크를 DB dBFS로 맞춘다 (예: -1)
#ifdef SFXCONV_VORBIS
#define STB_VORBIS_HEADER_ONLY
#include "stb_vorbis.c"
#endif
#define NOMINMAX
#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_DEVICE_IO
#define MA_NO_ENGINE
#define MA_NO_NODE_GRAPH
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_GENERATION
#include "../../../Source/ThirdParty/miniaudio/miniaudio.h"
#ifdef SFXCONV_VORBIS
#undef STB_VORBIS_HEADER_ONLY
#include "stb_vorbis.c"
#endif

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#define NOMINMAX
#include <windows.h>

static std::wstring Widen(const char* s)
{
    int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, nullptr, 0);
    std::wstring w(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s, -1, w.data(), n);
    if (!w.empty() && w.back() == L'\0') w.pop_back();
    return w;
}

int wmain(int argc, wchar_t** wargv)
{
    std::vector<std::string> args;
    for (int i = 0; i < argc; ++i)
    {
        int n = WideCharToMultiByte(CP_UTF8, 0, wargv[i], -1, nullptr, 0, nullptr, nullptr);
        std::string s(n, '\0');
        WideCharToMultiByte(CP_UTF8, 0, wargv[i], -1, s.data(), n, nullptr, nullptr);
        if (!s.empty() && s.back() == '\0') s.pop_back();
        args.push_back(s);
    }
    if (args.size() < 2) { std::fprintf(stderr, "usage: sfxconv <in> <out.wav> [options]\n"); return 2; }

    const std::string In = args[1];
    std::string Out;
    bool bInfo = false, bMono = false, bTrim = false;
    ma_uint32 Rate = 44100;
    double Start = 0, Max = -1, FadeIn = 0, FadeOut = 0, PeakDb = 1;   // PeakDb > 0 = 정규화 안 함
    for (size_t i = 2; i < args.size(); ++i)
    {
        const std::string& a = args[i];
        auto Next = [&]() { return (i + 1 < args.size()) ? std::atof(args[++i].c_str()) : 0.0; };
        if (a == "--info") bInfo = true;
        else if (a == "--mono") bMono = true;
        else if (a == "--trim") bTrim = true;
        else if (a == "--rate") Rate = (ma_uint32)Next();
        else if (a == "--start") Start = Next();
        else if (a == "--max") Max = Next();
        else if (a == "--fade-in") FadeIn = Next();
        else if (a == "--fade-out") FadeOut = Next();
        else if (a == "--peak") PeakDb = Next();
        else if (Out.empty() && a.rfind("--", 0) != 0) Out = a;
    }

    // 디코드: f32, 원래 채널, 목표 샘플레이트
    ma_decoder_config Cfg = ma_decoder_config_init(ma_format_f32, 0, Rate);
    ma_decoder Dec;
    std::wstring WIn = Widen(In.c_str());
    if (ma_decoder_init_file_w(WIn.c_str(), &Cfg, &Dec) != MA_SUCCESS)
    {
        std::fprintf(stderr, "decode failed: %s\n", In.c_str());
        return 1;
    }
    const ma_uint32 Ch = Dec.outputChannels;
    std::vector<float> Pcm;
    {
        float Buf[4096 * 8];
        const ma_uint64 Want = 4096;
        for (;;)
        {
            ma_uint64 Got = 0;
            ma_decoder_read_pcm_frames(&Dec, Buf, Want, &Got);
            if (Got == 0) break;
            Pcm.insert(Pcm.end(), Buf, Buf + Got * Ch);
        }
    }
    ma_decoder_uninit(&Dec);
    size_t Frames = Pcm.size() / Ch;

    if (bInfo)
    {
        std::printf("%.3fs ch=%u rate=%u\n", (double)Frames / Rate, Ch, Rate);
        return 0;
    }
    if (Out.empty()) { std::fprintf(stderr, "no output path\n"); return 2; }

    // 모노
    ma_uint32 OutCh = Ch;
    if (bMono && Ch > 1)
    {
        std::vector<float> M(Frames);
        for (size_t f = 0; f < Frames; ++f)
        {
            float s = 0;
            for (ma_uint32 c = 0; c < Ch; ++c) s += Pcm[f * Ch + c];
            M[f] = s / Ch;
        }
        Pcm.swap(M);
        OutCh = 1;
    }

    // 자르기
    size_t Begin = (size_t)std::max(0.0, Start * Rate);
    size_t End = Frames;
    if (bTrim)
    {
        const float Th = 0.00316f;   // -50 dBFS
        auto Loud = [&](size_t f) { for (ma_uint32 c = 0; c < OutCh; ++c) if (std::fabs(Pcm[f * OutCh + c]) > Th) return true; return false; };
        while (Begin < End && !Loud(Begin)) ++Begin;
        while (End > Begin && !Loud(End - 1)) --End;
    }
    if (Max > 0) End = std::min(End, Begin + (size_t)(Max * Rate));
    if (Begin >= End) { std::fprintf(stderr, "empty after trim\n"); return 1; }
    std::vector<float> Clip(Pcm.begin() + Begin * OutCh, Pcm.begin() + End * OutCh);
    const size_t N = End - Begin;

    // 페이드
    const size_t Fi = (size_t)(FadeIn * Rate), Fo = (size_t)(FadeOut * Rate);
    for (size_t f = 0; f < N; ++f)
    {
        float g = 1.0f;
        if (Fi && f < Fi) g *= (float)f / Fi;
        if (Fo && f + Fo > N) g *= (float)(N - f) / Fo;
        for (ma_uint32 c = 0; c < OutCh; ++c) Clip[f * OutCh + c] *= g;
    }

    // 정규화
    float Peak = 0;
    for (float s : Clip) Peak = std::max(Peak, std::fabs(s));
    if (PeakDb <= 0 && Peak > 1e-6f)
    {
        const float Gain = std::pow(10.0f, (float)PeakDb / 20.0f) / Peak;
        for (float& s : Clip) s *= Gain;
        Peak *= Gain;
    }

    // 16비트 WAV
    std::vector<ma_int16> S16(Clip.size());
    for (size_t i = 0; i < Clip.size(); ++i)
    {
        float v = std::max(-1.0f, std::min(1.0f, Clip[i]));
        S16[i] = (ma_int16)std::lrint(v * 32767.0f);
    }
    ma_encoder_config ECfg = ma_encoder_config_init(ma_encoding_format_wav, ma_format_s16, OutCh, Rate);
    ma_encoder Enc;
    std::wstring WOut = Widen(Out.c_str());
    if (ma_encoder_init_file_w(WOut.c_str(), &ECfg, &Enc) != MA_SUCCESS) { std::fprintf(stderr, "encode failed: %s\n", Out.c_str()); return 1; }
    ma_uint64 Written = 0;
    ma_encoder_write_pcm_frames(&Enc, S16.data(), N, &Written);
    ma_encoder_uninit(&Enc);
    std::printf("%s: %.3fs ch=%u rate=%u peak=%.1fdB\n", Out.c_str(), (double)N / Rate, OutCh, Rate, 20.0 * std::log10(std::max(Peak, 1e-6f)));
    return 0;
}
