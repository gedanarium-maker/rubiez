# Rubież

Izometryczne RPG akcji w realiach pogranicza polsko-krzyżackiego około 1408–1410 roku. Nacisk na realizm i walor edukacyjny obok fabuły.

![Scena testowa](docs/scena-testowa.png)

## Uruchomienie

1. Pobierz [Godot 4.8](https://godotengine.org/download) (wersja standardowa, nie .NET).
2. W Godot wybierz **Importuj** i wskaż plik `project.godot` z tego folderu.
3. Naciśnij **F5**.

Sterowanie: lewy przycisk myszy (można przytrzymać) albo WASD to ruch, kółko myszy to przybliżenie.

## Co jest w środku

| Folder | Zawartość |
| --- | --- |
| `scripts/` | kod gry (GDScript): świat testowy, postać, kamera |
| `shaders/` | styl graficzny: pasma światła, ziarno, kontur tuszem, płomień |
| `scenes/` | sceny Godot |
| `data/` | treści fabularne i edukacyjne (opis w `data/README.md`) |
| `docs/` | zrzuty ekranu i notatki |

## Podział pracy

- Fabuła i treści edukacyjne: Michał (`data/`).
- Kod, grafika, dźwięk, integracja: Claude.

## Styl

Mroczny realizm w manierze malowanej ilustracji komiksowej, robiony na modelach 3D: kontur tuszem jako efekt ekranowy, światło w pasmach, przygaszone barwy ziemi, ciepło tylko od ognia.

Zrzut ekranu do testów: `godot --path . -- --screenshot=zrzut.png`.
