# Treści gry (fabuła i edukacja)

Ten folder należy do Michała. Gra wczytuje stąd teksty, więc można je pisać i poprawiać bez dotykania kodu.

## Kronika (`kronika/`)

Jedno hasło to jeden plik `.json`, np. `kapalin.json`:

| Pole | Co wpisać |
| --- | --- |
| `id` | krótka nazwa bez polskich znaków i spacji, taka sama jak nazwa pliku |
| `tytul` | nazwa hasła, wyświetlana graczowi |
| `kategoria` | np. `uzbrojenie`, `miejsce`, `stan`, `zjawisko`, `postac` |
| `tekst` | treść hasła, najlepiej 2 do 5 zdań |
| `uproszczenia_w_grze` | co gra pokazuje inaczej niż w rzeczywistości (może być puste) |
| `zrodla` | lista źródeł: książki, dokumenty, artykuły |

Kolejne typy treści (dialogi, zadania) dojdą, gdy prototyp będzie ich potrzebował.
