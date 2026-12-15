# Rubież

Izometryczne RPG akcji w realiach pogranicza polsko-krzyżackiego około 1408–1410 roku. Nacisk na realizm i walor edukacyjny obok fabuły.

![Scena testowa](docs/scena-testowa.png)

## Uruchomienie

1. Pobierz [Godot 4.8](https://godotengine.org/download) (wersja standardowa, nie .NET).
2. W Godot wybierz **Importuj** i wskaż plik `project.godot` z tego folderu.
3. Naciśnij **F5**.

Sterowanie: lewy przycisk myszy (można przytrzymać) albo WASD to ruch, Shift to bieg, prawy przycisk to pchnięcie sulicą, kółko myszy to przybliżenie.

## Co jest w środku

| Folder | Zawartość |
| --- | --- |
| `scripts/` | kod gry (GDScript): świat testowy, postać, kamera |
| `shaders/` | teren, filtr malarski, kontur tuszem |
| `scenes/` | sceny Godot |
| `data/` | treści fabularne i edukacyjne (opis w `data/README.md`) |
| `assets/` | tekstury i modele CC0 |
| `docs/` | zrzuty ekranu i notatki |

## Podział pracy

- Fabuła i treści edukacyjne: Michał (`data/`).
- Kod, grafika, dźwięk, integracja: Claude.

## Styl

Mroczny realizm z nutą malowanej ilustracji: zdjęciowe tekstury i modele CC0 (Poly Haven, lista w `assets/CREDITS.md`), budynki składane w kodzie według prawdziwej konstrukcji (chałupa zrębowa kryta strzechą, kurna, bez komina), światło PBR z cieniami kontaktowymi i mgłą, a na wierzchu filtr malarski i delikatny kontur tuszem.

## Postać

![Postać i animacje](docs/postac-animacje.png)

Zbrojny z ok. 1410 roku: lniana przeszywanica, wełniane nogawice, skórzane trzewiki, kapalin i sulica. Ciało pochodzi z otwartej bazy MakeHuman (CC0), szkielet ma 53 kości, animacje stania, chodu i truchtu pochodzą z prawdziwych nagrań motion capture (CMU), a pchnięcie sulicą jest animowane ręcznie. Model buduje skrypt:

```
pip install bpy
python tools/build_character.py tools/mh_data assets/characters/zbrojny.glb tools/mocap
```

Zrzut ekranu do testów: `godot --path . -- --screenshot=zrzut.png`.
