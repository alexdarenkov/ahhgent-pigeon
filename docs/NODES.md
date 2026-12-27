# Узлы сцен и значения Inspector

[Инструкция](../README.md) · [Код](SOURCE.md)

Путь задаёт вложенность относительно корня сцены. Все координаты локальные. X, Y, Z приведены в этом порядке, углы в градусах. Прочерк означает нулевой сдвиг или поворот. Для Scale по умолчанию используется (1, 1, 1). У каждого CSGBox3D включён Use Collision. Указанный тип сцены в столбце «Узел» означает Instance Child Scene.

## [scenes/Main.tscn](../scenes/Main.tscn)

| Путь | Узел | Position | Rotation ° | Size или Scale | Mesh или Material |
|---|---|---|---|---|---|
| Main | Node3D | — | — | — | — |
| Environment | WorldEnvironment | — | — | — | — |
| Sun | DirectionalLight3D | — | -22.35, -50.99, 0.00 | — | — |
| Region | NavigationRegion3D | — | — | — | world/plaza.tres |
| Region/Floor | CSGBox3D | 0, -0.18, 0 | — | 40, 0.36, 40 | Stone |
| Region/Side0 | Node3D | — | 0.00, 0.00, 0.00 | — | — |
| Region/Side0/Border | CSGBox3D | 0, 0.6, -19.81 | — | 40, 1.2, 0.38 | Wall |
| Region/Side0/Cap | CSGBox3D | 0, 1.23, -19.81 | — | 40, 0.13, 0.53 | Trim |
| Region/Side0/Planter0 | CSGBox3D | -12, 0.38, -14 | — | 3, 0.76, 3 | TreeBase |
| Region/Side0/Hedge0 | CSGBox3D | -12, 1.024, -14 | — | 2.84, 0.54, 2.84 | Leaves |
| Region/Side0/Trunk0 | CSGBox3D | -12, 2.48, -14 | — | 0.5, 2.5, 0.5 | Wood |
| Region/Side0/Planter1 | CSGBox3D | 12, 0.38, -14 | — | 3, 0.76, 3 | TreeBase |
| Region/Side0/Hedge1 | CSGBox3D | 12, 1.024, -14 | — | 2.84, 0.54, 2.84 | Leaves |
| Region/Side0/Trunk1 | CSGBox3D | 12, 2.48, -14 | — | 0.5, 2.5, 0.5 | Wood |
| Region/Side1 | Node3D | — | 0.00, 90.00, 0.00 | — | — |
| Region/Side1/Border | CSGBox3D | 0, 0.6, -19.81 | — | 40, 1.2, 0.38 | Wall |
| Region/Side1/Cap | CSGBox3D | 0, 1.23, -19.81 | — | 40, 0.13, 0.53 | Trim |
| Region/Side1/Planter0 | CSGBox3D | -12, 0.38, -14 | — | 3, 0.76, 3 | TreeBase |
| Region/Side1/Hedge0 | CSGBox3D | -12, 1.024, -14 | — | 2.84, 0.54, 2.84 | Leaves |
| Region/Side1/Trunk0 | CSGBox3D | -12, 2.48, -14 | — | 0.5, 2.5, 0.5 | Wood |
| Region/Side1/Planter1 | CSGBox3D | 12, 0.38, -14 | — | 3, 0.76, 3 | TreeBase |
| Region/Side1/Hedge1 | CSGBox3D | 12, 1.024, -14 | — | 2.84, 0.54, 2.84 | Leaves |
| Region/Side1/Trunk1 | CSGBox3D | 12, 2.48, -14 | — | 0.5, 2.5, 0.5 | Wood |
| Region/Side2 | Node3D | — | 0.00, 180.00, 0.00 | — | — |
| Region/Side2/Border | CSGBox3D | 0, 0.6, -19.81 | — | 40, 1.2, 0.38 | Wall |
| Region/Side2/Cap | CSGBox3D | 0, 1.23, -19.81 | — | 40, 0.13, 0.53 | Trim |
| Region/Side2/Planter0 | CSGBox3D | -12, 0.38, -14 | — | 3, 0.76, 3 | TreeBase |
| Region/Side2/Hedge0 | CSGBox3D | -12, 1.024, -14 | — | 2.84, 0.54, 2.84 | Leaves |
| Region/Side2/Trunk0 | CSGBox3D | -12, 2.48, -14 | — | 0.5, 2.5, 0.5 | Wood |
| Region/Side2/Planter1 | CSGBox3D | 12, 0.38, -14 | — | 3, 0.76, 3 | TreeBase |
| Region/Side2/Hedge1 | CSGBox3D | 12, 1.024, -14 | — | 2.84, 0.54, 2.84 | Leaves |
| Region/Side2/Trunk1 | CSGBox3D | 12, 2.48, -14 | — | 0.5, 2.5, 0.5 | Wood |
| Region/Side3 | Node3D | — | 0.00, 270.00, 0.00 | — | — |
| Region/Side3/Border | CSGBox3D | 0, 0.6, -19.81 | — | 40, 1.2, 0.38 | Wall |
| Region/Side3/Cap | CSGBox3D | 0, 1.23, -19.81 | — | 40, 0.13, 0.53 | Trim |
| Region/Side3/Planter0 | CSGBox3D | -12, 0.38, -14 | — | 3, 0.76, 3 | TreeBase |
| Region/Side3/Hedge0 | CSGBox3D | -12, 1.024, -14 | — | 2.84, 0.54, 2.84 | Leaves |
| Region/Side3/Trunk0 | CSGBox3D | -12, 2.48, -14 | — | 0.5, 2.5, 0.5 | Wood |
| Region/Side3/Planter1 | CSGBox3D | 12, 0.38, -14 | — | 3, 0.76, 3 | TreeBase |
| Region/Side3/Hedge1 | CSGBox3D | 12, 1.024, -14 | — | 2.84, 0.54, 2.84 | Leaves |
| Region/Side3/Trunk1 | CSGBox3D | 12, 2.48, -14 | — | 0.5, 2.5, 0.5 | Wood |
| Region/BenchLeft | Node3D | -5, 0, 2 | 0.00, 24.00, 0.00 | — | — |
| Region/BenchLeft/FootA | CSGBox3D | -1.4, 0.34, 0 | — | 0.15, 0.68, 0.8 | Iron |
| Region/BenchLeft/PostA | CSGBox3D | -1.4, 1, -0.411 | — | 0.135, 1.24, 0.125 | Iron |
| Region/BenchLeft/FootB | CSGBox3D | 1.4, 0.34, 0 | — | 0.15, 0.68, 0.8 | Iron |
| Region/BenchLeft/PostB | CSGBox3D | 1.4, 1, -0.411 | — | 0.135, 1.24, 0.125 | Iron |
| Region/BenchLeft/Seat | CSGBox3D | 0, 0.69, 0 | — | 3.85, 0.17, 1.02 | Wood |
| Region/BenchLeft/Back0 | CSGBox3D | 0, 1.126, -0.348 | — | 3.85, 0.291, 0.131 | Wood |
| Region/BenchLeft/Back1 | CSGBox3D | 0, 1.468, -0.348 | — | 3.85, 0.291, 0.131 | Wood |
| Region/BenchRight | Node3D | 5, 0, -2 | 0.00, -25.00, 0.00 | — | — |
| Region/BenchRight/FootA | CSGBox3D | -1.4, 0.34, 0 | — | 0.15, 0.68, 0.8 | Iron |
| Region/BenchRight/PostA | CSGBox3D | -1.4, 1, -0.411 | — | 0.135, 1.24, 0.125 | Iron |
| Region/BenchRight/FootB | CSGBox3D | 1.4, 0.34, 0 | — | 0.15, 0.68, 0.8 | Iron |
| Region/BenchRight/PostB | CSGBox3D | 1.4, 1, -0.411 | — | 0.135, 1.24, 0.125 | Iron |
| Region/BenchRight/Seat | CSGBox3D | 0, 0.69, 0 | — | 3.85, 0.17, 1.02 | Wood |
| Region/BenchRight/Back0 | CSGBox3D | 0, 1.126, -0.348 | — | 3.85, 0.291, 0.131 | Wood |
| Region/BenchRight/Back1 | CSGBox3D | 0, 1.468, -0.348 | — | 3.85, 0.291, 0.131 | Wood |
| Region/Roof | CSGBox3D | 0, 0.419, 11.5 | — | 8, 0.838, 4 | Wall |
| Region/RoofTop | CSGBox3D | 0, 0.909, 11.5 | — | 8.16, 0.142, 4.16 | Trim |
| Region/Parapet | CSGBox3D | 0, 1.19, 13.33 | — | 8, 0.42, 0.28 | Wall |
| Crumbs | Node3D | — | — | — | — |
| Crumbs/Crumb01 | Marker3D | -9, 0, -8 | — | — | — |
| Crumbs/Crumb02 | Marker3D | -7, 0, 6 | — | — | — |
| Crumbs/Crumb03 | Marker3D | 9, 0, -8 | — | — | — |
| Crumbs/Crumb04 | Marker3D | 7, 0, 8 | — | — | — |
| Crumbs/Crumb05 | Marker3D | 2, 0, 1 | — | — | — |
| Crumbs/Crumb06 | Marker3D | -1, 0, -6 | — | — | — |
| Crumbs/Crumb07 | Marker3D | 3, 0, -11 | — | — | — |
| Crumbs/Crumb08 | Marker3D | -11, 0, -1 | — | — | — |
| Crumbs/Crumb09 | Marker3D | 10, 0, 1 | — | — | — |
| Crumbs/Crumb10 | Marker3D | -3, 0, 8 | — | — | — |
| City | Node3D | — | — | — | — |
| Lobby | Node3D | — | — | — | — |
| Lobby/Camera | Camera3D | 0, 2.06, 13.95 | -8.00, 0.00, 0.00 | — | — |
| Lobby/Star | scenes/Bird.tscn | 0.72, 1.404, 11.22 | 0.00, 138.00, 0.00 | — | — |
| Actors | Node3D | — | — | — | — |
| Spawner | MultiplayerSpawner | — | — | — | — |
| UI | CanvasLayer | — | — | — | — |
| Region/KioskNorth | CSGBox3D | -8.4, 1.46, -5.8 | — | 3, 2.92, 2 | Iron |
| Region/CorniceNorth | CSGBox3D | -8.4, 3, -5.8 | — | 3.54, 0.18, 2.54 | Iron |
| Region/KioskSouth | CSGBox3D | 8.4, 1.46, 5.8 | — | 3, 2.92, 2 | Iron |
| Region/CorniceSouth | CSGBox3D | 8.4, 3, 5.8 | — | 3.54, 0.18, 2.54 | Iron |
| Lobby/Star/Contact | scenes/Contact.tscn | 0, -0.418, 0.06 | — | — | — |

## [scenes/Pigeon.tscn](../scenes/Pigeon.tscn)

| Путь | Узел | Position | Rotation ° | Size или Scale | Mesh или Material |
|---|---|---|---|---|---|
| Pigeon | CharacterBody3D | — | — | — | — |
| Hitbox | CollisionShape3D | 0, 0.61, 0 | — | — | Hitbox |
| Model | scenes/PigeonVisual.tscn | 0, 0.42, 0 | — | — | — |
| Agent | NavigationAgent3D | — | — | — | — |
| Sync | MultiplayerSynchronizer | — | — | — | — |
| Controls | Node | — | — | — | — |
| Pivot | Node3D | 0, 1.57, 0 | — | — | — |
| Pivot/Arm | SpringArm3D | — | — | — | CameraBall |
| Pivot/Arm/Camera | Camera3D | — | — | — | — |
| Pivot/Arm/Camera/Ray | RayCast3D | — | — | — | — |
| WallProbe | RayCast3D | 0, 0.53, 0 | — | — | — |
| Contact | scenes/Contact.tscn | 0, 0.008, 0.06 | — | — | — |

## [scenes/PigeonVisual.tscn](../scenes/PigeonVisual.tscn)

| Путь | Узел | Position | Rotation ° | Size или Scale | Mesh или Material |
|---|---|---|---|---|---|
| PigeonVisual | Node3D | — | — | — | — |
| Body | scenes/Bird.tscn | — | — | — | — |
| Skin | Node3D | 0, -0.42, 0 | — | — | — |
| WeaponMount | Node3D | 0.399, 0.192, -0.36 | — | — | — |
| Grip | MeshInstance3D | — | — | — | models/Fold_WingGrip.res |

## [scenes/Bird.tscn](../scenes/Bird.tscn)

| Путь | Узел | Position | Rotation ° | Size или Scale | Mesh или Material |
|---|---|---|---|---|---|
| Bird | Node3D | — | — | — | — |
| Head | MeshInstance3D | — | — | — | models/Pigeon_Head.res |
| LeftLeg | MeshInstance3D | -0.126576, -0.10356, -0.048052 | — | — | models/Pigeon_LeftLeg.res |
| LeftWing | MeshInstance3D | -0.18752, 0.23632, -0.12306 | — | — | models/Pigeon_LeftWing.res |
| RightLeg | MeshInstance3D | 0.126576, -0.10356, 0.012892 | — | — | models/Pigeon_RightLeg.res |
| RightWing | MeshInstance3D | 0.18752, 0.23632, -0.12306 | — | — | models/Pigeon_RightWing.res |
| Tail | MeshInstance3D | 0, -0.07426, 0.29886 | — | — | models/Pigeon_Tail.res |

## [scenes/Glock18.tscn](../scenes/Glock18.tscn)

| Путь | Узел | Position | Rotation ° | Size или Scale | Mesh или Material |
|---|---|---|---|---|---|
| Glock18 | Node3D | — | — | — | — |
| Frame | MeshInstance3D | — | — | — | models/Glock18_Frame.res |
| Slide | MeshInstance3D | — | — | — | models/Glock18_Slide.res |

## [scenes/USP.tscn](../scenes/USP.tscn)

| Путь | Узел | Position | Rotation ° | Size или Scale | Mesh или Material |
|---|---|---|---|---|---|
| USP | Node3D | — | — | — | — |
| Frame | MeshInstance3D | — | — | — | models/USP_Frame_001.res |
| Slide | MeshInstance3D | — | — | — | models/USP_Slide_001.res |

## [scenes/Contact.tscn](../scenes/Contact.tscn)

| Путь | Узел | Position | Rotation ° | Size или Scale | Mesh или Material |
|---|---|---|---|---|---|
| Contact | Decal | — | — | — | — |

Меши Bird, Grip, Glock18 и USP хранятся в models. Параметры PBR сохранены в ресурсах ArrayMesh. Преобразования крыльев и лап заданы относительно точек вращения. Инструкции по пересборке приведены в README.md.
