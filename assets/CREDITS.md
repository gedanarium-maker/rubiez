# Źródła assetów

Wszystkie tekstury i modele w `textures/` i `models/` pochodzą z [Poly Haven](https://polyhaven.com) i są na licencji [CC0](https://polyhaven.com/license) (domena publiczna, także do użytku komercyjnego). Modele zostały uproszczone i spakowane narzędziem gltfpack.

Tekstury: thatch_roof_angled, clay_plaster, medieval_wood, rustic_stone_wall, brown_mud_02, sparse_grass, forest_ground_04, bark_brown_02, dark_wooden_planks, rough_linen, poly_wool_herringbone, brown_leather.

Modele: Barrel_01, wooden_crate_01, wooden_bucket_01, stone_fire_pit, tree_stump_01, rock_moss_set_01, wicker_basket_01, shrub_01, fern_02, dead_tree_trunk, wooden_ladder, grass_medium_01, boulder_01, dry_branches_medium_01, wooden_axe.

## Postać

`characters/zbrojny.glb` powstaje skryptem `tools/build_character.py` z otwartej bazy [MakeHuman / MPFB](https://github.com/makehumancommunity/mpfb2) (siatka ciała, targety, szkielet "game_engine", wagi skórowania), na licencji CC0. Potrzebne pliki danych są w `tools/mh_data/`. Strój, uzbrojenie i animacje są zrobione w tym skrypcie.

Animacje stania, chodu i truchtu pochodzą z bazy nagrań motion capture Carnegie Mellon University ([mocap.cs.cmu.edu](http://mocap.cs.cmu.edu), wolne do każdego użytku; klipy 35_01, 16_35, 77_02 w `tools/mocap/`) i są przenoszone na szkielet postaci skryptem `tools/retarget.py`. Pchnięcie sulicą jest animowane ręcznie.
