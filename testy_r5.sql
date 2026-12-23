-- ============================================================================
-- KOMPLETNY ZESTAW TESTÓW WERYFIKUJĄCYCH ZGODNOŚĆ Z RAPORTEM
-- Baza: System Ewidencji Zakładu Karnego (PostgreSQL)
-- ============================================================================
BEGIN;

-- ============================================================================
-- 1. TESTY FUNKCJI SKALARNYCH (CZĘŚĆ A)
-- ============================================================================
DO $$
DECLARE
    v_wynik_int INT;
    v_wynik_bool BOOLEAN;
    v_oczekiwane_dni INT;
BEGIN
    RAISE NOTICE '=== [1] TESTY FUNKCJI SKALARNYCH ===';

    -- 1.1 wolne_miejsca_w_celi()
    -- Cela 1 (C-001): pojemność 2, aktywni osadzeni: id=10 i id=20 -> 0 wolnych
    v_wynik_int := wolne_miejsca_w_celi(1);
    ASSERT v_wynik_int = 0, format('Błąd: cela 1 powinna mieć 0 wolnych miejsc, otrzymano %s', v_wynik_int);

    -- Cela 18 (A-005): pojemność 10, aktywny osadzony: id=100 -> 9 wolnych
    v_wynik_int := wolne_miejsca_w_celi(18);
    ASSERT v_wynik_int = 9, format('Błąd: cela 18 powinna mieć 9 wolnych miejsc, otrzymano %s', v_wynik_int);

    -- Cela 12 (C-005): pojemność 2, brak aktywnych -> 2 wolne
    v_wynik_int := wolne_miejsca_w_celi(12);
    ASSERT v_wynik_int = 2, format('Błąd: cela 12 powinna mieć 2 wolne miejsca, otrzymano %s', v_wynik_int);

    -- Nieistniejąca cela -> powinien polecieć wyjątek
    BEGIN
        PERFORM wolne_miejsca_w_celi(99999);
        RAISE EXCEPTION 'Błąd: wolne_miejsca_w_celi(99999) nie rzuciło wyjątku!';
    EXCEPTION WHEN raise_exception THEN
        NULL; -- oczekiwane
    END;
    RAISE NOTICE '[PASS] wolne_miejsca_w_celi() działa poprawnie.';

    -- 1.2 czy_moze_odbyc_widzenie()
    -- Aktywny osadzony (id=1), zwykła cela (20), poprawne godziny (10:00), brak limitu w 2026-12 -> TRUE
    v_wynik_bool := czy_moze_odbyc_widzenie(1, TIMESTAMP '2026-12-10 10:00:00', 'matka');
    ASSERT v_wynik_bool IS TRUE, 'Błąd: osadzony id=1 powinien móc odbyć widzenie o 10:00.';

    -- Wywołanie 2-argumentowe (zgodnie z raport.txt, domyślne p_relacja = NULL)
    v_wynik_bool := czy_moze_odbyc_widzenie(1, TIMESTAMP '2026-12-10 08:00:00');
    ASSERT v_wynik_bool IS TRUE, 'Błąd: granica 08:00 powinna zwracać TRUE.';

    v_wynik_bool := czy_moze_odbyc_widzenie(1, TIMESTAMP '2026-12-10 15:45:00');
    ASSERT v_wynik_bool IS TRUE, 'Błąd: granica 15:45 powinna zwracać TRUE.';

    -- Poza godzinami (07:59 i 15:46) -> FALSE
    v_wynik_bool := czy_moze_odbyc_widzenie(1, TIMESTAMP '2026-12-10 07:59:59', 'matka');
    ASSERT v_wynik_bool IS FALSE, 'Błąd: godzina 07:59:59 powinna zwracać FALSE.';

    v_wynik_bool := czy_moze_odbyc_widzenie(1, TIMESTAMP '2026-12-10 15:45:01', 'matka');
    ASSERT v_wynik_bool IS FALSE, 'Błąd: godzina 15:45:01 powinna zwracać FALSE.';

    -- Nieaktywny osadzony (id=7 ma status 'zwolniony') -> FALSE
    v_wynik_bool := czy_moze_odbyc_widzenie(7, TIMESTAMP '2026-12-10 10:00:00', 'matka');
    ASSERT v_wynik_bool IS FALSE, 'Błąd: zwolniony więzień id=7 nie powinien móc odbyć widzenia.';

    -- Izolatka: osadzony id=45 przebywa w celi 16 (IZ-001, izolatka)
    v_wynik_bool := czy_moze_odbyc_widzenie(45, TIMESTAMP '2026-12-10 10:00:00', 'siostra');
    ASSERT v_wynik_bool IS FALSE, 'Błąd: więzień w izolatce nie może mieć widzenia z siostrą.';

    v_wynik_bool := czy_moze_odbyc_widzenie(45, TIMESTAMP '2026-12-10 10:00:00', 'Adwokat');
    ASSERT v_wynik_bool IS TRUE, 'Błąd: więzień w izolatce powinien móc mieć widzenie z adwokatem.';

    v_wynik_bool := czy_moze_odbyc_widzenie(45, TIMESTAMP '2026-12-10 10:00:00', 'kurator');
    ASSERT v_wynik_bool IS TRUE, 'Błąd: więzień w izolatce powinien móc mieć widzenie z kuratorem.';

    -- Limit miesięczny: osadzony id=63 ma już 4 widzenia prywatne w 2026-11
    v_wynik_bool := czy_moze_odbyc_widzenie(63, TIMESTAMP '2026-11-28 10:00:00', 'znajomy');
    ASSERT v_wynik_bool IS FALSE, 'Błąd: osadzony id=63 przekroczył limit miesięczny w 2026-11.';

    v_wynik_bool := czy_moze_odbyc_widzenie(63, TIMESTAMP '2026-11-28 10:00:00', 'adwokat');
    ASSERT v_wynik_bool IS TRUE, 'Błąd: adwokat powinien być wyłączony z limitu miesięcznego.';
    RAISE NOTICE '[PASS] czy_moze_odbyc_widzenie() działa poprawnie.';

    -- 1.3 pozostale_dni_kary()
    -- Osadzony id=1: jeden aktywny wyrok do 2031-05-15
    v_oczekiwane_dni := GREATEST(0, DATE '2031-05-15' - CURRENT_DATE);
    v_wynik_int := pozostale_dni_kary(1);
    ASSERT v_wynik_int = v_oczekiwane_dni,
        format('Błąd: pozostale_dni_kary(1) = %s, oczekiwano %s', v_wynik_int, v_oczekiwane_dni);

    -- Osadzony id=18: dwa aktywne wyroki (2027-10-22 i 2028-05-11) -> bierze MAX
    v_oczekiwane_dni := GREATEST(0, DATE '2028-05-11' - CURRENT_DATE);
    v_wynik_int := pozostale_dni_kary(18);
    ASSERT v_wynik_int = v_oczekiwane_dni,
        format('Błąd: pozostale_dni_kary(18) = %s, oczekiwano %s', v_wynik_int, v_oczekiwane_dni);

    -- Osadzony id=7: brak aktywnych wyroków -> 0
    v_wynik_int := pozostale_dni_kary(7);
    ASSERT v_wynik_int = 0, format('Błąd: pozostale_dni_kary(7) powinno wynosić 0, otrzymano %s', v_wynik_int);
    RAISE NOTICE '[PASS] pozostale_dni_kary() działa poprawnie.';
END $$;


-- ============================================================================
-- 2. TESTY FUNKCJI RAPORTOWYCH I REKOMENDACYJNYCH (CZĘŚĆ B)
-- ============================================================================
DO $$
DECLARE
    v_liczba_blokow INT;
    v_suma_wolnych BIGINT;
    v_wspolosadzeni_cnt INT;
    v_nagrody BIGINT;
    v_bojki BIGINT;
    v_bilans BIGINT;
    v_rek_cnt INT;
    v_pokrycie_cnt INT;
BEGIN
    RAISE NOTICE '=== [2] TESTY FUNKCJI RAPORTOWYCH ===';

    -- 2.1 raport_oblozenia_blokow()
    SELECT COUNT(*), SUM(wolne_miejsca)
    INTO v_liczba_blokow, v_suma_wolnych
    FROM raport_oblozenia_blokow();

    ASSERT v_liczba_blokow = 5, format('Błąd: oczekiwano 5 bloków (A,B,C,D,IZ), jest %s', v_liczba_blokow);
    ASSERT (SELECT SUM(pojemnosc_calkowita - zajete_miejsca) FROM raport_oblozenia_blokow()) = v_suma_wolnych,
        'Błąd niespójności sumy wolnych miejsc w raport_oblozenia_blokow().';
    RAISE NOTICE '[PASS] raport_oblozenia_blokow() zwraca 5 bloków i spójne sumy.';

    -- 2.2 historia_wspolosadzonych()
    -- Więzień id=1 w celi 20 (od 2022-03-23) dzielił ją z: 7, 61, 64, 89 (4 osoby)
    SELECT COUNT(*)
    INTO v_wspolosadzeni_cnt
    FROM historia_wspolosadzonych(1);

    ASSERT v_wspolosadzeni_cnt = 4,
        format('Błąd: historia_wspolosadzonych(1) powinna zwrócić 4 rekordy, zwrócono %s', v_wspolosadzeni_cnt);
    ASSERT NOT EXISTS (
        SELECT 1 FROM historia_wspolosadzonych(1) WHERE czas_wspolnego_pobytu <= INTERVAL '0'
    ), 'Błąd: znaleziono wspólny pobyt o niedodatnim czasie trwania.';
    RAISE NOTICE '[PASS] historia_wspolosadzonych(1) wykryła wszystkich 4 współosadzonych.';

    -- 2.3 bilans_dyscyplinarny_wieznia()
    -- Więzień id=4: 1 nagroda, 2 bójki -> bilans -1
    SELECT liczba_nagrod, liczba_bojek, bilans_punktowy
    INTO v_nagrody, v_bojki, v_bilans
    FROM bilans_dyscyplinarny_wieznia(4);

    ASSERT v_nagrody = 1 AND v_bojki = 2 AND v_bilans = -1,
        format('Błąd bilansu id=4: nagrody=%, bojki=%, bilans=%', v_nagrody, v_bojki, v_bilans);

    -- Więzień id=15: 2 nagrody, 1 inne, 0 przewinień punktowanych -> bilans +2
    SELECT liczba_nagrod, bilans_punktowy
    INTO v_nagrody, v_bilans
    FROM bilans_dyscyplinarny_wieznia(15);

    ASSERT v_nagrody = 2 AND v_bilans = 2,
        format('Błąd bilansu id=15: nagrody=%, bilans=%', v_nagrody, v_bilans);
    RAISE NOTICE '[PASS] bilans_dyscyplinarny_wieznia() działa poprawnie.';

    -- 2.4 Dodatkowe funkcje z funkcje.sql (rekomenduj_cele_dla_wieznia, raport_pokrycia_cel)
    UPDATE wiezniowie SET kategoria_ochronna = 'wspolpracujacy' WHERE id_wieznia = 1;
    SELECT COUNT(*) INTO v_rek_cnt FROM rekomenduj_cele_dla_wieznia(1, 'zamkniety');
    ASSERT v_rek_cnt > 0, 'Błąd: rekomenduj_cele_dla_wieznia nie zwróciła żadnych cel.';

    SELECT COUNT(*) INTO v_pokrycie_cnt FROM raport_pokrycia_cel();
    ASSERT v_pokrycie_cnt > 0, 'Błąd: raport_pokrycia_cel() nie zwrócił wyników.';
    RAISE NOTICE '[PASS] Funkcje rekomendacyjne i pokrycia działają poprawnie.';
END $$;


-- ============================================================================
-- 3. TESTY TRIGGERÓW (1 - 7)
-- ============================================================================
DO $$
DECLARE
    v_data_do_stara TIMESTAMP;
    v_aktywne_cnt INT;
    v_status VARCHAR(20);
    v_wolne_przed INT;
    v_wolne_po INT;
BEGIN
    RAISE NOTICE '=== [3] TESTY TRIGGERÓW ===';

    -- 3.1 Trigger 1 i 2: Blokada operacji dla nieaktywnych osadzonych
    -- Więzień id=7 ('zwolniony'), id=12 ('przeniesiony'), id=34 ('zbiegly'), id=24 ('zmarly')
    FOREACH v_status IN ARRAY ARRAY['7', '12', '34', '24'] LOOP
        BEGIN
            INSERT INTO przydzialy_cel (id_wieznia, id_celi, data_od, data_do)
            VALUES (v_status::INT, 12, CURRENT_TIMESTAMP, NULL);
            RAISE EXCEPTION 'Błąd: pozwolono na przydział celi dla nieaktywnego więźnia id=%', v_status;
        EXCEPTION WHEN raise_exception THEN
            NULL; -- oczekiwane
        END;
    END LOOP;

    BEGIN
        INSERT INTO widzenia (id_wieznia, imie_odwiedzajacego, nazwisko_odwiedzajacego, relacja, data_widzenia, czas_trwania_min)
        VALUES (7, 'Jan', 'Kowalski', 'brat', TIMESTAMP '2026-12-10 10:00:00', 60);
        RAISE EXCEPTION 'Błąd: pozwolono na rejestrację widzenia dla zwolnionego więźnia id=7!';
    EXCEPTION WHEN raise_exception THEN
        NULL; -- oczekiwane
    END;
    RAISE NOTICE '[PASS] Triggery 1 & 2 blokują przydziały i widzenia dla nieaktywnych więźniów.';

    -- 3.2 Trigger 3: Automatyczne zamknięcie poprzedniej celi przy przydziale nowej
    -- Więzień id=1 jest obecnie w celi 20 (id_przydzialu=2, data_do IS NULL). Przenosimy do pustej celi 12.
    INSERT INTO przydzialy_cel (id_wieznia, id_celi, data_od, data_do)
    VALUES (1, 12, TIMESTAMP '2026-12-04 10:00:00', NULL);

    SELECT data_do INTO v_data_do_stara FROM przydzialy_cel WHERE id_przydzialu = 2;
    SELECT COUNT(*) INTO v_aktywne_cnt FROM przydzialy_cel WHERE id_wieznia = 1 AND data_do IS NULL;

    ASSERT v_data_do_stara = TIMESTAMP '2026-12-04 10:00:00',
        format('Błąd: stary przydział powinien mieć data_do = 2026-12-04 10:00:00, ma %s', v_data_do_stara);
    ASSERT v_aktywne_cnt = 1,
        format('Błąd: więzień id=1 powinien mieć dokładnie 1 aktywny przydział, ma %s', v_aktywne_cnt);
    RAISE NOTICE '[PASS] Trigger 3 automatycznie domyka poprzednią celę zachowując ciągłość dat.';

    -- 3.3 Trigger 4: Weryfikacja pojemności celi (INSERT i UPDATE)
    -- Cela 1 jest pełna (2/2: więźniowie 10 i 20)
    BEGIN
        INSERT INTO przydzialy_cel (id_wieznia, id_celi, data_od, data_do)
        VALUES (1, 1, TIMESTAMP '2026-12-04 11:00:00', NULL);
        RAISE EXCEPTION 'Błąd: pozwolono wstawić osadzonego do pełnej celi nr 1!';
    EXCEPTION WHEN raise_exception THEN
        NULL; -- oczekiwane
    END;

    -- Próba przeniesienia przez UPDATE do pełnej celi 1 również musi zostać zablokowana
    BEGIN
        UPDATE przydzialy_cel SET id_celi = 1 WHERE id_wieznia = 1 AND data_do IS NULL;
        RAISE EXCEPTION 'Błąd: pozwolono przenieść osadzonego przez UPDATE do pełnej celi nr 1!';
    EXCEPTION WHEN raise_exception THEN
        NULL; -- oczekiwane
    END;

    -- UPDATE na rekordzie już będącym w pełnej celi 1 (bez zmiany celi) powinien przejść (wykluczenie samego siebie)
    UPDATE przydzialy_cel
    SET data_od = data_od + INTERVAL '1 second'
    WHERE id_przydzialu = 17;
    RAISE NOTICE '[PASS] Trigger 4 poprawnie pilnuje pojemności celi przy INSERT i UPDATE.';

    -- 3.4 Trigger 5: Automatyczne zamykanie zakwaterowania przy zmianie statusu więźnia
    -- Więzień id=2 ('osadzony') w celi 15 (id_przydzialu=3)
    v_wolne_przed := wolne_miejsca_w_celi(15);
    UPDATE wiezniowie SET status = 'przeniesiony' WHERE id_wieznia = 2;
    v_wolne_po := wolne_miejsca_w_celi(15);

    ASSERT (SELECT data_do IS NOT NULL FROM przydzialy_cel WHERE id_przydzialu = 3),
        'Błąd: zmiana statusu więźnia na przeniesiony nie zamknęła przydziału celi.';
    ASSERT v_wolne_po = v_wolne_przed + 1,
        'Błąd: liczba wolnych miejsc w celi 15 nie wzrosła po zmianie statusu więźnia.';
    RAISE NOTICE '[PASS] Trigger 5 automatycznie zamyka celę przy zmianie statusu więźnia.';

    -- 3.5 Trigger 6: Automatyczne domykanie wyroków i zwolnienie więźnia (+ kaskada na celę)
    -- Więzień id=18 ma DWA aktywne wyroki (id_wyroku 22 i 23) i jest w celi 40 (id_przydzialu 32)
    UPDATE wyroki SET rzeczywista_data_zakonczenia = CURRENT_DATE WHERE id_wyroku = 22;

    SELECT status INTO v_status FROM wiezniowie WHERE id_wieznia = 18;
    ASSERT v_status = 'osadzony',
        format('Błąd: po zamknięciu 1 z 2 wyroków status id=18 powinien być osadzony, jest %s', v_status);

    -- Zamknięcie drugiego (ostatniego) wyroku -> status 'zwolniony' + zamknięcie celi 40
    UPDATE wyroki SET rzeczywista_data_zakonczenia = CURRENT_DATE WHERE id_wyroku = 23;

    SELECT status INTO v_status FROM wiezniowie WHERE id_wieznia = 18;
    ASSERT v_status = 'zwolniony',
        format('Błąd: po zamknięciu ostatniego wyroku status id=18 powinien być zwolniony, jest %s', v_status);
    ASSERT (SELECT data_do IS NOT NULL FROM przydzialy_cel WHERE id_przydzialu = 32),
        'Błąd: po automatycznym zwolnieniu więźnia nie zamknęła się jego cela (kaskada Trigger 6 -> Trigger 5).';
    RAISE NOTICE '[PASS] Trigger 6 zwalnia więźnia po ostatnim wyroku i kaskadowo zwalnia celę.';

    -- 3.6 Trigger 7: Restrykcje widzeń dla izolatki
    -- Więzień id=45 przebywa w celi 16 (izolatka)
    BEGIN
        INSERT INTO widzenia (id_wieznia, imie_odwiedzajacego, nazwisko_odwiedzajacego, relacja, data_widzenia, czas_trwania_min)
        VALUES (45, 'Anna', 'Nowak', 'siostra', TIMESTAMP '2026-12-10 10:00:00', 60);
        RAISE EXCEPTION 'Błąd: pozwolono na widzenie z siostrą dla osadzonego w izolatce!';
    EXCEPTION WHEN raise_exception THEN
        NULL; -- oczekiwane
    END;

    BEGIN
        INSERT INTO widzenia (id_wieznia, imie_odwiedzajacego, nazwisko_odwiedzajacego, relacja, data_widzenia, czas_trwania_min)
        VALUES (45, 'Anna', 'Nowak', NULL, TIMESTAMP '2026-12-10 10:00:00', 60);
        RAISE EXCEPTION 'Błąd: pozwolono na widzenie bez podanej relacji (NULL) w izolatce!';
    EXCEPTION WHEN raise_exception THEN
        NULL; -- oczekiwane
    END;

    -- Adwokat i kurator muszą przejść
    INSERT INTO widzenia (id_wieznia, imie_odwiedzajacego, nazwisko_odwiedzajacego, relacja, data_widzenia, czas_trwania_min)
    VALUES (45, 'Marek', 'Prawnik', 'Adwokat', TIMESTAMP '2026-12-10 10:00:00', 60);
    INSERT INTO widzenia (id_wieznia, imie_odwiedzajacego, nazwisko_odwiedzajacego, relacja, data_widzenia, czas_trwania_min)
    VALUES (45, 'Ewa', 'Kuratorka', 'kurator', TIMESTAMP '2026-12-10 11:00:00', 60);
    RAISE NOTICE '[PASS] Trigger 7 poprawnie egzekwuje restrykcje izolatki przy widzeniach.';
END $$;


-- ============================================================================
-- 4. TESTY RÓL, UPRAWNIEŃ KOLUMNOWYCH I LEAST PRIVILEGE (RBAC)
-- ============================================================================
DO $$
DECLARE
    v_cnt INT;
    v_pesel VARCHAR;
BEGIN
    RAISE NOTICE '=== [4] TESTY RÓL I UPRAWNIEŃ ===';

    -- ------------------------------------------------------------------------
    -- 4.1 Rola: dzial_ewidencji
    -- ------------------------------------------------------------------------
    SET LOCAL ROLE dzial_ewidencji;

    -- Dozwolone: SELECT na wiezniowie (z pesel), wyroki, przydzialy_cel, cele
    SELECT pesel INTO v_pesel FROM wiezniowie WHERE id_wieznia = 3;
    PERFORM 1 FROM wyroki LIMIT 1;
    PERFORM 1 FROM przydzialy_cel LIMIT 1;
    PERFORM 1 FROM cele LIMIT 1;

    -- Dozwolone: INSERT / UPDATE na wiezniowie
    INSERT INTO wiezniowie (numer_ewidencyjny, pesel, imie, nazwisko, data_urodzenia, data_przyjecia, status)
    VALUES ('ZK/2026/99901', '90010112345', 'Jan', 'Testowy', '1990-01-01', CURRENT_TIMESTAMP, 'osadzony');

    -- Zabronione: DELETE na wiezniowie
    BEGIN
        DELETE FROM wiezniowie WHERE numer_ewidencyjny = 'ZK/2026/99901';
        RAISE EXCEPTION 'Błąd RBAC: dzial_ewidencji nie powinien móc usuwać z wiezniowie!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    -- Zabronione: dostęp do incydenty i widzenia
    BEGIN
        PERFORM 1 FROM incydenty LIMIT 1;
        RAISE EXCEPTION 'Błąd RBAC: dzial_ewidencji nie powinien mieć dostępu do incydenty!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    -- TEST ZNALEZIONEJ LUKI: INSERT INTO przydzialy_cel wywołuje SELECT ... FROM cele FOR UPDATE
    BEGIN
        INSERT INTO przydzialy_cel (id_wieznia, id_celi, data_od, data_do)
        VALUES ((SELECT id_wieznia FROM wiezniowie WHERE numer_ewidencyjny = 'ZK/2026/99901'), 12, CURRENT_TIMESTAMP, NULL);
        RAISE NOTICE '[PASS] dzial_ewidencji może przydzielić celę (FOR UPDATE działa).';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE '[UWAGA/DEFECT] dzial_ewidencji NIE może wykonać INSERT do przydzialy_cel: brak UPDATE na cele dla FOR UPDATE w triggerze 4 (lub brak SECURITY DEFINER na fn_weryfikuj_pojemnosc_celi)!';
    END;

    RESET ROLE;
    RAISE NOTICE '[PASS] Testy uprawnień dla dzial_ewidencji zakończone.';

    -- ------------------------------------------------------------------------
    -- 4.2 Rola: wychowawca
    -- ------------------------------------------------------------------------
    SET LOCAL ROLE wychowawca;

    -- Dozwolone kolumny z wiezniowie (bez pesel) oraz tabele wyroki, cele, przydzialy_cel, widzenia, incydenty
    PERFORM id_wieznia, numer_ewidencyjny, imie, nazwisko, data_urodzenia, status FROM wiezniowie LIMIT 1;
    PERFORM 1 FROM wyroki LIMIT 1;
    PERFORM 1 FROM widzenia LIMIT 1;

    -- Dozwolone: INSERT do incydenty
    INSERT INTO incydenty (id_wieznia, id_funkcjonariusza, data_zdarzenia, typ, opis)
    VALUES (3, 1, CURRENT_TIMESTAMP, 'nagroda', 'Test wychowawcy');

    -- Zabronione: odczyt PESEL
    BEGIN
        PERFORM pesel FROM wiezniowie LIMIT 1;
        RAISE EXCEPTION 'Błąd RBAC: wychowawca nie powinien widzieć kolumny pesel!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    -- Zabronione: UPDATE incydenty
    BEGIN
        UPDATE incydenty SET opis = 'zmiana' WHERE id_incydentu = 1;
        RAISE EXCEPTION 'Błąd RBAC: wychowawca nie powinien móc modyfikować incydenty!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    RESET ROLE;
    RAISE NOTICE '[PASS] wychowawca: dostęp do dozwolonych kolumn/tabel działa, PESEL i UPDATE zablokowane.';

    -- ------------------------------------------------------------------------
    -- 4.3 Rola: funkcjonariusz_ochrony
    -- ------------------------------------------------------------------------
    SET LOCAL ROLE funkcjonariusz_ochrony;

    PERFORM id_wieznia, numer_ewidencyjny, imie, nazwisko, data_urodzenia, status FROM wiezniowie LIMIT 1;
    PERFORM 1 FROM cele LIMIT 1;
    PERFORM 1 FROM personel LIMIT 1;

    INSERT INTO incydenty (id_wieznia, id_funkcjonariusza, data_zdarzenia, typ, opis)
    VALUES (3, 2, CURRENT_TIMESTAMP, 'inne', 'Test ochrony');

    -- Zabronione: PESEL, wyroki, modyfikacja incydentów
    BEGIN
        PERFORM pesel FROM wiezniowie LIMIT 1;
        RAISE EXCEPTION 'Błąd RBAC: funkcjonariusz_ochrony nie powinien widzieć PESEL!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    BEGIN
        PERFORM 1 FROM wyroki LIMIT 1;
        RAISE EXCEPTION 'Błąd RBAC: funkcjonariusz_ochrony nie powinien widzieć wyroki!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    BEGIN
        DELETE FROM incydenty WHERE id_incydentu = 1;
        RAISE EXCEPTION 'Błąd RBAC: funkcjonariusz_ochrony nie powinien móc usuwać incydentów!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    RESET ROLE;
    RAISE NOTICE '[PASS] funkcjonariusz_ochrony: uprawnienia zgodne z raportem.';

    -- ------------------------------------------------------------------------
    -- 4.4 Rola: biuro_widzen
    -- ------------------------------------------------------------------------
    SET LOCAL ROLE biuro_widzen;

    -- Dozwolone 5 kolumn z wiezniowie
    PERFORM id_wieznia, numer_ewidencyjny, imie, nazwisko, status FROM wiezniowie LIMIT 1;

    -- Dozwolone: SELECT, INSERT, UPDATE na widzenia
    INSERT INTO widzenia (id_wieznia, imie_odwiedzajacego, nazwisko_odwiedzajacego, relacja, data_widzenia, czas_trwania_min)
    VALUES (3, 'Tomasz', 'Test', 'brat', TIMESTAMP '2026-12-10 10:00:00', 45);
    UPDATE widzenia SET czas_trwania_min = 60 WHERE id_wieznia = 3 AND imie_odwiedzajacego = 'Tomasz' AND nazwisko_odwiedzajacego = 'Test';

    -- Zabronione: data_urodzenia / pesel na wiezniowie, wyroki, DELETE na widzenia
    BEGIN
        PERFORM data_urodzenia FROM wiezniowie LIMIT 1;
        RAISE EXCEPTION 'Błąd RBAC: biuro_widzen nie powinno widzieć data_urodzenia!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    BEGIN
        PERFORM pesel FROM wiezniowie LIMIT 1;
        RAISE EXCEPTION 'Błąd RBAC: biuro_widzen nie powinno widzieć pesel!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    BEGIN
        DELETE FROM widzenia WHERE id_widzenia = 1;
        RAISE EXCEPTION 'Błąd RBAC: biuro_widzen nie powinno móc usuwać z widzenia!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    RESET ROLE;
    RAISE NOTICE '[PASS] biuro_widzen: uprawnienia zgodne z raportem.';

    -- ------------------------------------------------------------------------
    -- 4.5 Rola: dyrektor_jednostki
    -- ------------------------------------------------------------------------
    SET LOCAL ROLE dyrektor_jednostki;

    SELECT COUNT(*) INTO v_cnt FROM wiezniowie;
    PERFORM pesel FROM wiezniowie LIMIT 1;
    PERFORM 1 FROM wyroki LIMIT 1;
    PERFORM 1 FROM incydenty LIMIT 1;
    PERFORM 1 FROM widzenia LIMIT 1;

    BEGIN
        UPDATE wiezniowie SET nazwisko = 'Zmiana' WHERE id_wieznia = 3;
        RAISE EXCEPTION 'Błąd RBAC: dyrektor_jednostki powinien mieć tylko odczyt!';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    RESET ROLE;
    RAISE NOTICE '[PASS] dyrektor_jednostki: pełny odczyt, brak możliwości zapisu.';

    -- ------------------------------------------------------------------------
    -- 4.6 Rola: admin_systemu
    -- ------------------------------------------------------------------------
    SET LOCAL ROLE admin_systemu;
    PERFORM 1 FROM wiezniowie LIMIT 1;
    CREATE TEMP TABLE tmp_test_ddl (id INT);
    DROP TABLE tmp_test_ddl;
    RESET ROLE;
    RAISE NOTICE '[PASS] admin_systemu: pełne uprawnienia w tym DDL.';
END $$;

ROLLBACK;
