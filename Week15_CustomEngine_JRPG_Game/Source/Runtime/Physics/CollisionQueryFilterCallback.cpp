#include "EnginePCH.h"
#include "Physics/CollisionQueryFilterCallback.h"

#include "Components/PrimitiveComponent.h"
#include "Components/ShapeComponent.h"
#include "GameFramework/Actor.h"
#include "Physics/PhysicsScene.h"

#include <PxShape.h>

FCollisionQueryFilterCallback::FCollisionQueryFilterCallback(
	const FPhysicsScene& InScene, const AActor* InIgnoreActor, bool bInBlockingOnly)
	: PhysicsScene(InScene), IgnoreActor(InIgnoreActor), bBlockingOnly(bInBlockingOnly)
{
}

physx::PxQueryHitType::Enum FCollisionQueryFilterCallback::preFilter(const physx::PxFilterData&,
	const physx::PxShape* Shape, const physx::PxRigidActor* Actor, physx::PxHitFlags&)
{
	if (Shape->getFlags().isSet(physx::PxShapeFlag::eTRIGGER_SHAPE))
	{
		return physx::PxQueryHitType::eNONE;
	}

	const UPrimitiveComponent* Component = PhysicsScene.FindHitComponent(Actor);
	const AActor* Owner = Component ? Component->GetOwner() : nullptr;
	if (!Owner || Owner == IgnoreActor || !Owner->GetActorEnableCollision())
	{
		return physx::PxQueryHitType::eNONE;
	}

	if (bBlockingOnly)
	{
		// 스켈레탈 본 바디는 제외한다. 카메라·캐릭터 이동이 래그돌에 걸리지 않게 한다
		const bool bShape = Cast<UShapeComponent>(Component) != nullptr;
		const bool bHeightfield = Shape->getGeometryType() == physx::PxGeometryType::eHEIGHTFIELD;
		const bool bMesh = Component->GetMeshData() != nullptr;
		if (bHeightfield)
		{
			if (!Component->IsShown(true))
			{
				return physx::PxQueryHitType::eNONE;
			}
		}
		else if (bShape)
		{
			// 도형(Box 등)은 안 보이는 관문 벽으로 쓰므로 숨겨져도 bBlockComponent가 켜져 있으면 막는다
			if (!Component->bBlockComponent)
			{
				return physx::PxQueryHitType::eNONE;
			}
		}
		else if (!bMesh || !Component->bBlockComponent || !Component->IsShown(true))
		{
			return physx::PxQueryHitType::eNONE;
		}
	}
	else if (Cast<UShapeComponent>(Component))
	{
		// 도형(Box·Sphere·Capsule)은 보통 트리거라 건너뛴다. bBlockComponent를 켠 도형은 숨겨져 있어도 막는다
		// [STAGE-12] 게임에서 안 보이는 관문 벽 (Box Component, 에디터에서는 와이어프레임)
		if (!Component->bBlockComponent)
		{
			return physx::PxQueryHitType::eNONE;
		}
	}
	else if (!Component->IsShown(true))
	{
		return physx::PxQueryHitType::eNONE;
	}
	return physx::PxQueryHitType::eBLOCK;
}

// PhysX 필터 인터페이스의 후처리 반환값
physx::PxQueryHitType::Enum FCollisionQueryFilterCallback::postFilter(
	const physx::PxFilterData&, const physx::PxQueryHit&)
{
	return physx::PxQueryHitType::eBLOCK;
}