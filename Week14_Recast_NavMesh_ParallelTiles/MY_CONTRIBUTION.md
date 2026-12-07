# [W14] RecastNavigation 1.6.0 기반 병렬 타일 NavMesh & 길찾기 시스템

- **기간**: 2026-11-26 ~ 12-02
- **원본 레포지토리 / 브랜치**: `hhj-ini/WEEK14_TEAM6` (`dev`)

## 본인 구현 내역

- **RecastNavigation 1.6.0 SDK 통합 및 PImpl 격리**: `UNavigationSystemV1`, `ANavigationData`, `ARecastNavMesh`, `FPImplRecastNavMesh`, `FNavigationOctree`, `ANavMeshBoundsVolume` 아키텍처 구축
- **병렬 타일 NavMesh 빌드 (`FRecastNavMeshGenerator`)**: Custom Deleter RAII 스마트 포인터로 Recast/Detour 리소스 관리, 멀티스레드 병렬 타일 빌드 구현
- **지오메트리 추출 & PIE 연동**: StaticMesh 및 **Landscape 지오메트리 추출(`RecastGeometryExport`)** 연동, PIE 시작 시 빌드된 NavMesh 데이터 복제(`CopyNavMeshFrom`)
- **네비게이션 쿼리 & 클릭 이동**: `FindPathSync`, `ProjectPointToNavigation`, `NavigationRaycast`, `GetRandomReachablePointInRadius` 구현, 클릭-투-무브 경로 추종 및 `RecastDebugRenderer` 경로/메시 시각화
- *(참고: 45MB 초과 바이너리 `DefaultProject/Content/FBX/BistroInterior/BistroInterior_Static.fbx.bin` 60.75MB 제외)*
