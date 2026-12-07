# [W15] 자체 엔진 기반 JRPG 최종 게임 제작 (UI/Lua, XInput, 물리/렌더링 최적화)

- **기간**: 2026-12-03 ~ 12-06
- **원본 레포지토리 / 브랜치**: `Seokwon-Park/Techlab4_Week15_Team7` (`main`)

## 본인 구현 내역

- **Runtime UI Lua 바인딩 & 폰트 아틀라스**: Runtime UI 시스템 Lua 바인딩, `Galmuri11` 픽셀 폰트 아틀라스, JRPG 전투/비전투 위젯(공유 AP, 다중 적, 회피 그리드, 머리 위 HP/데미지 추적, 티어별 UI 진화, 일시정지/설정 메뉴) 구현
- **XInput 게임패드 & 럼블 피드백**: XInput 게임패드 입력 통합, 진동(Rumble) 피드백 및 컨트롤 안내 UI 구현
- **엔진 물리 & 렌더링 트러블슈팅 / 최적화**:
  - 계단 앞턱 모서리에서 PhysX 캡슐 sweep의 기울어진 노멀로 인해 StepUp 착지가 취소되는 문제를 `IsWalkableFloor` 내 짧은 레이캐스트 재판정으로 해결
  - 캐릭터 이동 쿼리가 `bBlockComponent=false` 메시를 무시하도록 물리 쿼리 필터링 수정
  - 씬 내 Foliage 프롭 Decimate & Cell-Merge로 렌더링 부하 최적화 및 동일 평면 Z-파이팅 해결
- **데이터 주도 콘텐츠 통합**: `jrpg_text` 기반 스토리 씬, `jrpg_fx` / `jrpg_present` 연출 및 오디오(BGM 5곡, SFX 21종) 통합, 단일 월드 캠퍼스 씬 구성
