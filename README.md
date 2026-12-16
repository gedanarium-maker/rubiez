# Rubież

Izometryczne RPG akcji na Pomorzu Gdańskim (dzisiejsze województwo pomorskie) w czasie wojny trzynastoletniej, 1454–1466. Nacisk na realizm i walor edukacyjny obok fabuły.

![Wieś](docs/wies.png)

## Uruchomienie

1. Pobierz [Godot 4.8](https://godotengine.org/download) (wersja standardowa, nie .NET).
2. W Godot wybierz **Importuj** i wskaż plik `project.godot` z tego folderu.
3. Naciśnij **F5**.

Sterowanie: lewy przycisk myszy (można przytrzymać) albo WASD to ruch, kliknięcie w przeciwnika to podejście i pchnięcie, prawy przycisk to pchnięcie w stronę kursora, Shift to bieg, B to opatrzenie ran, kółko myszy to przybliżenie, R po śmierci zaczyna od nowa.

## Wieś

Fikcyjna wieś kaszubska koło Żarnowca jesienią 1461 roku, w układzie owalnicy typowym dla Pomorza: osiem zagród wokół owalnego nawsia ze stawem, drewniany kościół z osobną dzwonnicą i cmentarzem, karczma przy trakcie na Gdańsk, kuźnia na skraju wsi (ogień z dala od strzech), studnie z żurawiami, stogi, płoty z żerdzi i ogrody. Za stodołami pasy pól w trójpolówce: zaorane pod ozimine, ściernisko ze snopkami żyta i ugór. Jedna zagroda jest spalona, a przy niej stoją najemnicy zakonu na rekwizycji. Układ jest w `scripts/village.gd`.

## Walka

Każde trafienie wybiera strefę ciała (głowa, tułów, ręka, noga), a każda strefa ma swój pancerz: kapalin lub salada, brygantyna, przeszywanica, nogawice. Pancerz inaczej znosi pchnięcie, cięcie i obuch. Grot, który nie przebije płytek, odbiera tylko siły, a przebicie zostawia ranę, która krwawi do opatrzenia. Rana nogi spowalnia, rana ręki osłabia cios, zmęczony walczący pcha słabiej. Najemnicy walczą za żołd: z każdą raną tracą odwagę, a gdy ta pęknie, uciekają i opatrują się z dala od wroga. Pierwsze zetknięcie z pancerzem czy raną otwiera hasło Kroniki z `data/kronika/`.

## Co jest w środku

| Folder | Zawartość |
| --- | --- |
| `scripts/` | kod gry (GDScript): wieś, postać, walka, przeciwnicy, interfejs, kamera |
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

## Tryb iluminacji (eksperyment)

![Iluminacja](docs/iluminacja.png)

Klawisz F2 przełącza obraz na stylizację średniowiecznej miniatury z rękopisu: płaskie plamy barw z palety pigmentów iluminatorów (cynober, ultramaryna, grynszpan, ochra, siena, umbra), światło bez cieni rzucanych, kontur atramentem, pergamin i złocona rama. Od startu: `-- --styl=iluminacja`. Filtr jest w `shaders/illumination.gdshader`. W tym trybie drzewa i rośliny łąki są malowane jak na miniaturach (liście z konturem, kwitnące ziela): to płaskie karty zwrócone do kamery, rysowane po filtrze, żeby zachować każdy szczegół. Obrazki tworzy własny skrypt `python tools/paint_trees.py assets/textures/iluminacja`. Budynki dostają w tym trybie malowane tekstury (strzecha, gont, drewno, deski, kamienie polne) z `python tools/paint_textures.py assets/textures/iluminacja`; budynki i postacie oznaczają się w buforze szablonu (stencil), więc filtr ich nie rozmywa, tylko obwodzi atramentem każdy bal i krawędź.

![Drzewa iluminacji](docs/iluminacja-drzewa.png)

### Postacie w iluminacji

![Postacie w iluminacji](docs/postacie-iluminacja.png)

W trybie iluminacji postacie mają własne, ręcznie zaprojektowane tekstury malowane kreską (jedna mapa 4096 px na stronnictwo, wspólna dla twarzy, dłoni i całego stroju). Generator `python tools/paint_figures.py tools/mh_data assets/textures/iluminacja` wypala położenie każdego punktu ciała w 3D i maluje według anatomii: szwy pikowania przeszywanicy wzdłuż rąk i poł, trójki cynowanych (u zaciężnych zakonu mosiężnych) nitów brygantyny i lamy na brzuchu, rzemienie z klamrami na rozcięciu, obszycie skórą, szew z tyłu nogawic, rzemień z klamrą przy trzewikach, brwi, powieki, nos i usta, zarost albo brodę. Gdańszczanin nosi nogawice dwudzielne w barwach miasta (czerwień i biel), czeski zaciężny zgrzebne zielone z łatą na kolanie. Model dostał pas biodrowy z mosiężną klamrą, kaletkę, puginał (Gdańsk) albo tasak (zakon); hełmy mają malowany grzbiet, wieniec nitów i zawinięte rondo. Czyste brzegi dekoltu, pach i poł wycina kanał alfa tekstury. Kółkiem myszy można teraz przybliżyć kamerę bardziej niż dotąd.

## Postać

![Postać i animacje](docs/postac-animacje.png)

Zaciężny z lat 1460: lniana przeszywanica, brygantyna w czerwonym suknie (barwy Gdańska), wełniane nogawice, skórzane trzewiki, kapalin i sulica. Najemnik zakonu nosi brygantynę w czarnym suknie i saladę. Ciało pochodzi z otwartej bazy MakeHuman (CC0), szkielet ma 53 kości, animacje stania, chodu i truchtu pochodzą z prawdziwych nagrań motion capture (CMU), a pchnięcie sulicą jest animowane ręcznie. Model buduje skrypt:

```
pip install bpy
python tools/build_character.py tools/mh_data assets/characters/zbrojny.glb tools/mocap kapalin
python tools/build_character.py tools/mh_data assets/characters/najemnik_zakonu.glb tools/mocap salada
```

Zrzut ekranu do testów: `godot --path . -- --screenshot=zrzut.png [--zoom=40] [--spawn=x,z] [--demo] [--autofight]`.
