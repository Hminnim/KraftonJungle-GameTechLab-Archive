# [W13] PhysX 차량 물리 시스템 & Rigid-to-Skeletal FBX 임포트

- **기간**: 2026-11-23 ~ 11-25
- **원본 레포지토리 / 브랜치**: `grukall/Week13_Team7` (`main`)

## 본인 구현 내역

- `FPhysXVehicleManager` 구현 및 자체 엔진 `PhysScene`·`BodyInstance` 연동 (`PxBatchQuery` 배치 서스펜션 레이캐스트, 타이어 마찰 테이블 Dirty 관리)
- `UWheeledVehicleMovementComponent`(714+ LOC), `AWheeledVehicle`, `PlayerController` 입력 및 `SkeletalMeshComponent` 휠 본 실시간 동기화
- `FbxImporter` 스케일링, 리지드 메시 차량의 스켈레탈 계층 자동 변환, 휠 자동 감지·직렬화, 차체 충돌 개선
- 차량 주행 튜닝 파라미터, PIE 디버그 툴, 사운드·이펙트 및 시연 씬(`VehicleTest.scene`) 완성
