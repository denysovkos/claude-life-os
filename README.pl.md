<p align="center">
  <img src="brand/logo.png" width="120" alt="Life OS">
</p>

<h1 align="center">Life OS</h1>

<p align="center">
  <b>Twoje papiery pod kontrolą.</b><br>
  Otwartoźródłowy skill dla Claude na Gmail, Google Drive i Supabase
</p>

<p align="center">
  <a href="https://github.com/denysovkos/claude-life-os/releases/latest/download/life-os.zip"><img src="https://img.shields.io/badge/Pobierz-life--os.zip-D97757?style=for-the-badge&logo=anthropic&logoColor=white" alt="Pobierz life-os.zip"></a>
</p>

<p align="center">
  <a href="https://github.com/denysovkos/claude-life-os/releases/latest"><img src="https://img.shields.io/github/v/release/denysovkos/claude-life-os?style=flat-square&color=D97757&label=release" alt="Latest release"></a>
  <a href="https://github.com/denysovkos/claude-life-os/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/denysovkos/claude-life-os/ci.yml?branch=main&style=flat-square&label=CI" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/denysovkos/claude-life-os?style=flat-square&color=1F2937" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/languages-10-4C8BD9?style=flat-square" alt="10 languages">
  <img src="https://img.shields.io/badge/countries-15-3FA37A?style=flat-square" alt="15 countries">
</p>

<p align="center"><a href="README.md">English</a> · <a href="README.uk.md">Українська</a> · <a href="README.de.md">Deutsch</a> · <b>Polski</b> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a> · <a href="README.it.md">Italiano</a> · <a href="README.nl.md">Nederlands</a> · <a href="README.ru.md">Русский</a> · <a href="README.pt.md">Português</a></p>

<p align="center">
  <img src="brand/linkedin-card.png" width="100%" alt="Life OS: codzienny brief i odpowiedzi w każdym czacie Claude">
</p>

Osobisty system do papierów. Czyta Twój Gmail i Dysk Google, prowadzi indeks wszystkich
formalnych dokumentów, listów, umów i rachunków w bazie danych, która należy do Ciebie,
i pilnuje, żeby żaden termin, automatyczne przedłużenie ani koniec ważności nie umknął.
Pytasz zwykłym językiem, w dowolnym czacie Claude: „kiedy wygasa mój paszport”, „czy
mogę jeszcze wypowiedzieć siłownię”, „co umowa najmu mówi o zwierzętach”.

Zbudowała go jedna osoba dla własnego życia i przez miesiąc używała go codziennie. Teraz
staje się czymś, co każdy może zainstalować. Programowanie nie jest potrzebne: Claude
prowadzi przez każdy krok.

## Instalacja

To jest dla zwykłego Claude: claude.ai w przeglądarce albo aplikacja Claude na komputer
lub telefon.

**1. Pobierz skill: [life-os.zip](https://github.com/denysovkos/claude-life-os/releases/latest/download/life-os.zip)** (nie rozpakowuj go). To jeden skill, który
zawiera wszystko: konfigurację, pocztę, pliki, nocną kontrolę, miesięczny przegląd i
odpowiedzi na Twoje pytania. Link zawsze prowadzi do najnowszej wersji
([wszystkie wydania](https://github.com/denysovkos/claude-life-os/releases)).

**2. Dodaj go do Claude.** W Claude otwórz **Settings** → **Capabilities**, włącz
**Code execution and file creation** (skille tego potrzebują), potem w sekcji **Skills**
kliknij **Upload skill** i wybierz `life-os.zip`.

**3. Połącz konta.** **Settings** → **Connectors**: Google Drive, Gmail i Supabase;
opcjonalnie także Google Calendar, Todoist, Craft.

**4. Otwórz nowy czat i napisz: `set up life os`.** Dalej prowadzi Claude. Zada kilka
pytań (język, kraj, z jakich aplikacji korzystasz), utworzy bazę danych i foldery na
Dysku i sprawdzi każdy krok przed następnym.

**5. Zainstaluj most Google Apps Script**, gdy Claude poprosi. To jeden plik, który
działa na Twoim koncie Google co 15 minut, nawet gdy Claude nie działa (nazwy przycisków
po angielsku; Google może je pokazać po polsku):

- script.google.com → **New project** → wklej kod pokazany przez Claude → zapisz;
- **Project Settings** → **Script Properties** → dodaj `SUPABASE_URL` i
  `SUPABASE_SECRET_KEY` (Claude powie, skąd je wziąć; klucz wpisujesz tylko tam, nigdy do
  czatu);
- wybierz funkcję `install` → **Run** → **Review permissions** → Twoje konto → „Google
  hasn't verified this app” → **Advanced** → **Go to Life OS bridge (unsafe)** →
  **Select all** → **Allow**. Ostrzeżenie jest normalne: to Twój własny skrypt,
  działający tylko na Twoim koncie.

Krok po kroku, z wyjaśnieniem każdego uprawnienia (po angielsku):
[docs/apps-script.md](docs/apps-script.md).

**6. Niech działa co noc.** Claude sam się nie uruchamia, więc utwórz cztery zaplanowane
uruchomienia, najlepiej w nocy i w tej kolejności: poczta o **01:05**, pliki o **02:05**,
nocna kontrola z codziennym briefem o **03:05** i miesięczny przegląd 1. dnia miesiąca o
**04:05**. Poczta najpierw, bo jej kategorie mówią mostowi, które załączniki skopiować;
pliki godzinę później indeksują je tej samej nocy; kontrola na końcu, żeby poranny brief
zawierał wszystko. Utwórz je jako zaplanowane zadania w Claude, każde z promptem z
[docs/scheduling.md](docs/scheduling.md) (po angielsku).

To wszystko, około 30 minut. Później w dowolnej chwili napisz **`life os doctor`**:
sprawdzi cały system i powie dokładnie, co naprawić.

**Aktualizacja:** pobierz [life-os.skill](https://github.com/denysovkos/claude-life-os/releases/latest/download/life-os.skill) (ten sam skill, spakowany do
aktualizacji), otwórz zainstalowany skill w **Settings → Capabilities → Skills** i zastąp
go tym plikiem; wcześniejsze wersje zostają w historii. Potem napisz `life os doctor`: sam wprowadzi
aktualizacje bazy i nowe przepisy.


### Czego potrzebujesz

- Konta Google (Gmail i Dysk Google).
- Planu Claude ze skillami i konektorami.
- Darmowego konta [Supabase](https://supabase.com). Supabase to baza danych z indeksem;
  darmowy plan wystarczy. Projekt Claude utworzy sam.
- Opcjonalnie: Todoist na zadania, Craft na miesięczny raport. Bez nich zadania i raporty
  przychodzą mailem i jako dokumenty Google.

## Co robi

- **Każdej nocy** czyta nową pocztę, dzieli ją na 10 kategorii (rachunki, urzędy, bank,
  umowy, podróże itd.), wyciąga kwoty i terminy płatności i tworzy zadanie, gdy musisz
  coś zrobić. Podróże i wizyty trafiają do kalendarza.
- **Ważne załączniki** (rachunki, umowy, pisma z urzędów) są automatycznie kopiowane na
  Dysk Google, odkładane do właściwego folderu i indeksowane z pełnym tekstem.
- **Śledzi terminy, nie tylko daty.** Karta pobytu, która wygasa; decyzja, od której
  można się odwołać w ciągu miesiąca; ubezpieczenie, które przedłuża się samo, jeśli nie
  wypowiesz go trzy miesiące wcześniej: każde staje się terminem z przypomnieniami, które
  pojawiają się coraz częściej. Sposób liczenia terminu zależy od Twojego kraju.
- **Krótki codzienny brief**, tylko w dni, gdy coś jest ważne. Bez wiadomości „wszystko
  w porządku”.
- **Miesięczny przegląd**: ile płacisz co miesiąc, co się zmieniło, co i do kiedy możesz
  wypowiedzieć, co trafi do zeznania podatkowego i co wygląda podejrzanie.
- **Teczka awaryjna**: dokument Google, odświeżany codziennie, z otwartymi sprawami,
  terminami, umowami, ubezpieczeniami, miejscem przechowywania oryginałów i kontaktami.
- **Dla całego gospodarstwa domowego.** Powiedz, czyje jeszcze dokumenty ma prowadzić
  (partnera, dzieci, rodzica), a każdy paszport, umowa i termin są przypisane tej
  osobie: brief mówi, czyj paszport wygasa, teczka awaryjna wymienia, kto z tobą
  mieszka, a na pytanie „co wkrótce wygasa Maksowi” jest odpowiedź.
- **Wypowiedzenia i odwołania.** Powiedz „wypowiedz umowę z siłownią” albo „odwołanie od
  decyzji podatkowej”, a napisze pismo z tego, co już wie: adresat i jego adres, numer
  umowy lub sprawy, termin rozwiązania, do kiedy pismo musi dotrzeć, a dla Niemiec także
  podstawa prawna. Czytasz i mówisz „tak”; PDF trafia do Drive obok umowy i do twojej
  skrzynki, z informacją, jak je wysłać. Wysyłasz ty, system nigdy, a brak potwierdzenia
  jest zgłaszany.

## Zadania w menedżerze zadań

Listę prowadzi baza, menedżer zadań tylko ją odzwierciedla, więc nic nie ginie, gdy
zmienisz aplikację albo nie używasz żadnej. Z Todoist dostajesz:

| Zadanie | Kiedy |
|---|---|
| `📅 Daily brief <data>: <najważniejsze>` | tylko w dni, gdy coś jest ważne; brief jest w opisie |
| `💌 <kategoria> <nadawca>: <co zrobić>` | list wymaga działania |
| `⚠️ <dokument> expires <data>: <plik>` | dokument wygasa w ciągu 30 dni |
| `🧾 Review <miesiąc>: <główna decyzja>` | raz w miesiącu, decyzje, które możesz podjąć tylko Ty |
| `⚠️ <zadanie> failed <data>` | nocne uruchomienie miało błędy |

Tytuły są w wybranym przez Ciebie języku; słowa `Daily brief` zostają po angielsku, bo
po nich system rozpoznaje własny brief. Zamknięcie zadania zamyka też termin za nim.
Więcej w [docs/tasks.md](docs/tasks.md) (po angielsku).

## Ustawienia

Wszystkie ustawienia są w jednej tabeli Twojej własnej bazy, `life_settings`, a każda
zmiana zapisuje się w `settings_history`, więc widać ją i można ją cofnąć. Żeby coś
zmienić, po prostu powiedz: „zmień język na angielski”, „przeprowadziłem się do
Hiszpanii”, „dodaj siostrę do teczki awaryjnej”. Gdy zmienia się kraj albo jego przepisy,
już policzone terminy są przeliczane, po tym jak Claude pokaże, co się przesunie.
Szczegóły w [docs/settings.md](docs/settings.md) (po angielsku).

## Języki i kraje

Pocztę system czyta w każdym języku. Własne komunikaty (briefy, zadania, raporty, teczka
awaryjna, nazwy folderów) są dostępne w tych językach:

| Język | Stan |
|---|---|
| English, Deutsch, Українська | kompletne i przetestowane |
| Polski, Français, Español, Italiano, Nederlands, Русский, Português | pełne tłumaczenie, sprawdzone na syntetycznych przykładach; mile widziana weryfikacja przez native speakerów |

Przepisy (jak liczyć termin na odwołanie, kiedy można wypowiedzieć umowę, do kiedy
zwrócić zakup, kiedy złożyć zeznanie) przychodzą w **pakiecie regionalnym**:

| Kraj | Stan |
|---|---|
| 🇩🇪 Niemcy | kompletne i przetestowane |
| 🇦🇹 🇫🇷 🇪🇸 🇮🇹 🇳🇱 🇵🇹 🇵🇱 🇬🇧 🇺🇸 🇺🇦 🇨🇭 🇧🇪 🇮🇪 🇷🇺 Austria, Francja, Hiszpania, Włochy, Holandia, Portugalia, Polska, Wielka Brytania, USA, Ukraina, Szwajcaria, Belgia, Irlandia, Rosja | beta: napisane na podstawie przepisów cytowanych w każdej regule, jeszcze nie sprawdzone lokalnie |

Wszędzie indziej system nadal śledzi każdą przeczytaną datę, ale używa ostrożnych
wartości zastępczych i pyta Cię o lokalne przepisy. Poprawki do pakietów beta albo nowy
kraj są bardzo mile widziane: [packs/README.md](packs/README.md).

## To nie jest porada prawna

Life OS to narzędzie do pilnowania dokumentów. Nie jest poradą prawną, podatkową ani
finansową. Terminy, okresy wypowiedzenia, terminy zwrotu i inne reguły, łącznie ze
wszystkimi pakietami regionalnymi, to ogólne wartości domyślne oparte na powszechnie
dostępnych przepisach. Mogą być niepełne, nieaktualne lub nieodpowiednie w Twojej
sprawie i nie zastępują prawnika, doradcy podatkowego ani urzędu, który do Ciebie
napisał. Dokument, który masz w ręku, zawsze ma pierwszeństwo przed wartością domyślną.

Oprogramowanie jest udostępniane „tak jak jest”, bez żadnych gwarancji (zob.
[LICENSE](LICENSE)). Autor i współtwórcy nie ponoszą żadnej odpowiedzialności za
przegapiony termin, szkodę, koszt ani inne skutki korzystania z niego lub polegania na
jego odpowiedziach. Każdy ważny dla Ciebie termin i decyzję sprawdź samodzielnie. Pełny
tekst: [DISCLAIMER.md](DISCLAIMER.md) (po angielsku).

## Prywatność i bezpieczeństwo

Twoje dane zostają na Twoich kontach: Twój Gmail, Twój Dysk, Twój projekt Supabase.
Pomiędzy nimi nie ma żadnego serwera i nikt inny nie ma dostępu. Baza jest zamknięta
tak, że jej publiczny interfejs nie zwraca niczego; czytać ją mogą tylko Claude (przez
Twój konektor) i Twój własny Apps Script. Pliki nigdy nie przechodzą przez AI: Google
przenosi je bezpośrednio z Gmaila na Dysk. Szczegóły w
[docs/security.md](docs/security.md) (po angielsku).

## Jak to działa

Wszystko, co musi się wydarzyć na czas, robią rzeczy, które nie zapominają: Google Apps
Script co 15 minut i zaplanowane zadania w bazie co noc. Claude robi tylko to, co wymaga
osądu: przeczytać list i zrozumieć, co znaczy. Baza jest jedynym źródłem prawdy; Todoist,
Craft i kalendarz tylko ją odzwierciedlają.

- [docs/architecture.md](docs/architecture.md): komponenty, model danych, droga jednego listu.
- [docs/apps-script.md](docs/apps-script.md): instalacja mostu.
- [docs/scheduling.md](docs/scheduling.md): nocny harmonogram: godziny, kolejność.
- [docs/tasks.md](docs/tasks.md): co trafia do menedżera zadań i jak się zamyka.
- [docs/settings.md](docs/settings.md): wszystkie ustawienia i co się dzieje, gdy się zmieniają.
- [docs/security.md](docs/security.md): klucze, uprawnienia, co widzi AI, kopie zapasowe.
- [docs/troubleshooting.md](docs/troubleshooting.md): każda awaria oryginału i co ją naprawia.

## Stan

Wczesna wersja. Baza, most i przetwarzanie poczty działały codziennie przez miesiąc w
prywatnej wersji oryginalnej, a potem zostały uogólnione. Skill instalacyjny i pakiety
są nowe. Spodziewaj się niedoskonałości i zgłaszaj je.
