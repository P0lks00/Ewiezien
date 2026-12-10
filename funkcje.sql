-- ============================================================================
-- A. FUNKCJE OPERACYJNE I POMOCNICZE (SKALARNE)
-- ============================================================================

-- 1. Zwraca liczbę wolnych miejsc w wskazanej celi
CREATE OR REPLACE FUNCTION wolne_miejsca_w_celi(p_id_celi INT)
RETURNS INT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_pojemnosc INT;
    v_zajete INT;
BEGIN
    SELECT pojemnosc INTO v_pojemnosc
    FROM cele
    WHERE id_celi = p_id_celi;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cela o id % nie istnieje.', p_id_celi;
    END IF;

    SELECT COUNT(*) INTO v_zajete
    FROM przydzialy_cel
    WHERE id_celi = p_id_celi
      AND data_do IS NULL;

    RETURN v_pojemnosc - v_zajete;
END;
$$;

-- 2. Kompleksowa weryfikacja uprawnień do widzenia (status, izolatka, godziny, limit miesięczny)
CREATE OR REPLACE FUNCTION czy_moze_odbyc_widzenie(
    p_id_wieznia INT,
    p_data TIMESTAMP,
    p_relacja VARCHAR DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_status VARCHAR(20);
    v_poziom_zab VARCHAR(20);
    v_liczba_widzen_w_miesiacu INT;
    v_godzina TIME;
BEGIN
    -- Sprawdzenie statusu osadzonego
    SELECT status INTO v_status
    FROM wiezniowie
    WHERE id_wieznia = p_id_wieznia;

    IF NOT FOUND OR v_status <> 'osadzony' THEN
        RETURN FALSE;
    END IF;

    -- Sprawdzenie aktualnego poziomu zabezpieczeń celi
    SELECT c.poziom_zabezpieczen INTO v_poziom_zab
    FROM przydzialy_cel p
    JOIN cele c ON p.id_celi = c.id_celi
    WHERE p.id_wieznia = p_id_wieznia
      AND p.data_do IS NULL;

    -- W izolatce dozwolone wyłącznie widzenia z adwokatem lub kuratorem
    IF v_poziom_zab = 'izolatka' THEN
        IF p_relacja IS NULL OR LOWER(p_relacja) NOT IN ('adwokat', 'kurator') THEN
            RETURN FALSE;
        END IF;
    END IF;

    -- Weryfikacja godzin odwiedzin (08:00 - 15:45)
    v_godzina := p_data::TIME;
    IF v_godzina < TIME '08:00:00' OR v_godzina > TIME '15:45:00' THEN
        RETURN FALSE;
    END IF;

    -- Weryfikacja miesięcznego limitu widzeń (max 3 widzenia w miesiącu kalendarzowym, z wyłączeniem adwokata/kuratora)
    IF p_relacja IS NULL OR LOWER(p_relacja) NOT IN ('adwokat', 'kurator') THEN
        SELECT COUNT(*) INTO v_liczba_widzen_w_miesiacu
        FROM widzenia
        WHERE id_wieznia = p_id_wieznia
          AND DATE_TRUNC('month', data_widzenia) = DATE_TRUNC('month', p_data)
          AND (relacja IS NULL OR LOWER(relacja) NOT IN ('adwokat', 'kurator'));

        IF v_liczba_widzen_w_miesiacu >= 3 THEN
            RETURN FALSE;
        END IF;
    END IF;

    RETURN TRUE;
END;
$$;

-- 3. Oblicza liczbę dni pozostałych do końca najdłuższego aktywnego wyroku
CREATE OR REPLACE FUNCTION pozostale_dni_kary(p_id_wieznia INT)
RETURNS INT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_max_data DATE;
BEGIN
    SELECT MAX(planowana_data_zakonczenia) INTO v_max_data
    FROM wyroki
    WHERE id_wieznia = p_id_wieznia
      AND rzeczywista_data_zakonczenia IS NULL;

    IF v_max_data IS NULL THEN
        RETURN 0;
    END IF;

    RETURN GREATEST(0, v_max_data - CURRENT_DATE);
END;
$$;

-- ============================================================================
-- B. FUNKCJE RAPORTOWE (RETURNS TABLE)
-- ============================================================================

-- 4. Raport obłożenia bloków w czasie rzeczywistym
CREATE OR REPLACE FUNCTION raport_oblozenia_blokow()
RETURNS TABLE (
    blok VARCHAR,
    liczba_cel BIGINT,
    pojemnosc_calkowita BIGINT,
    zajete_miejsca BIGINT,
    wolne_miejsca BIGINT,
    procent_oblozenia NUMERIC
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        c.blok,
        COUNT(DISTINCT c.id_celi) AS liczba_cel,
        SUM(c.pojemnosc)::BIGINT AS pojemnosc_calkowita,
        COUNT(p.id_przydzialu)::BIGINT AS zajete_miejsca,
        (SUM(c.pojemnosc) - COUNT(p.id_przydzialu))::BIGINT AS wolne_miejsca,
        ROUND((COUNT(p.id_przydzialu)::NUMERIC / NULLIF(SUM(c.pojemnosc), 0)) * 100, 2) AS procent_oblozenia
    FROM cele c
    LEFT JOIN przydzialy_cel p
        ON c.id_celi = p.id_celi AND p.data_do IS NULL
    GROUP BY c.blok
    ORDER BY c.blok;
$$;

-- 5. Historia współosadzonych (analiza konfliktów przy użyciu operatora OVERLAPS)
CREATE OR REPLACE FUNCTION historia_wspolosadzonych(p_id_wieznia INT)
RETURNS TABLE (
    id_wspolosadzonego INT,
    numer_ewidencyjny VARCHAR,
    imie_nazwisko TEXT,
    cela TEXT,
    wspolny_pobyt_od TIMESTAMP,
    wspolny_pobyt_do TIMESTAMP,
    czas_wspolnego_pobytu INTERVAL
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        w.id_wieznia AS id_wspolosadzonego,
        w.numer_ewidencyjny,
        (w.imie || ' ' || w.nazwisko) AS imie_nazwisko,
        (c.blok || '-' || c.numer_celi) AS cela,
        GREATEST(p1.data_od, p2.data_od) AS wspolny_pobyt_od,
        LEAST(COALESCE(p1.data_do, CURRENT_TIMESTAMP), COALESCE(p2.data_do, CURRENT_TIMESTAMP)) AS wspolny_pobyt_do,
        (LEAST(COALESCE(p1.data_do, CURRENT_TIMESTAMP), COALESCE(p2.data_do, CURRENT_TIMESTAMP))
         - GREATEST(p1.data_od, p2.data_od)) AS czas_wspolnego_pobytu
    FROM przydzialy_cel p1
    JOIN przydzialy_cel p2
        ON p1.id_celi = p2.id_celi
       AND p1.id_wieznia <> p2.id_wieznia
       AND (p1.data_od, COALESCE(p1.data_do, CURRENT_TIMESTAMP))
           OVERLAPS
           (p2.data_od, COALESCE(p2.data_do, CURRENT_TIMESTAMP))
    JOIN wiezniowie w ON p2.id_wieznia = w.id_wieznia
    JOIN cele c ON p1.id_celi = c.id_celi
    WHERE p1.id_wieznia = p_id_wieznia
    ORDER BY wspolny_pobyt_od DESC;
$$;

-- 6. Bilans dyscyplinarny więźnia (nagrody vs przewinienia)
CREATE OR REPLACE FUNCTION bilans_dyscyplinarny_wieznia(p_id_wieznia INT)
RETURNS TABLE (
    id_wieznia INT,
    numer_ewidencyjny VARCHAR,
    osadzony TEXT,
    liczba_nagrod BIGINT,
    liczba_bojek BIGINT,
    liczba_kontraband BIGINT,
    liczba_prob_ucieczki BIGINT,
    liczba_innych BIGINT,
    bilans_punktowy BIGINT
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        w.id_wieznia,
        w.numer_ewidencyjny,
        (w.imie || ' ' || w.nazwisko) AS osadzony,
        COUNT(*) FILTER (WHERE i.typ = 'nagroda') AS liczba_nagrod,
        COUNT(*) FILTER (WHERE i.typ = 'bojka') AS liczba_bojek,
        COUNT(*) FILTER (WHERE i.typ = 'kontrabanda') AS liczba_kontraband,
        COUNT(*) FILTER (WHERE i.typ = 'proba_ucieczki') AS liczba_prob_ucieczki,
        COUNT(*) FILTER (WHERE i.typ = 'inne') AS liczba_innych,
        (
            COUNT(*) FILTER (WHERE i.typ = 'nagroda')
            - COUNT(*) FILTER (WHERE i.typ IN ('bojka', 'kontrabanda', 'proba_ucieczki'))
        ) AS bilans_punktowy
    FROM wiezniowie w
    LEFT JOIN incydenty i ON w.id_wieznia = i.id_wieznia
    WHERE w.id_wieznia = p_id_wieznia
    GROUP BY w.id_wieznia, w.numer_ewidencyjny, w.imie, w.nazwisko;
$$;

-- 1. Dodanie kategorii ochronnej do tabeli wiezniowie
ALTER TABLE wiezniowie
ADD COLUMN IF NOT EXISTS kategoria_ochronna VARCHAR(30) NOT NULL DEFAULT 'standardowy'
CHECK (kategoria_ochronna IN ('standardowy', 'wspolpracujacy', 'zagrozony'));

-- 2. Rozszerzenie dozwolonych typów incydentów o formalne zgłoszenie informacyjne
ALTER TABLE incydenty
DROP CONSTRAINT IF EXISTS incydenty_typ_check;

ALTER TABLE incydenty
ADD CONSTRAINT incydenty_typ_check
CHECK (typ IN ('bojka', 'kontrabanda', 'proba_ucieczki', 'nagroda', 'zgloszenie_informacyjne', 'inne'));

-- 3. Rozszerzenie poziomów zabezpieczeń cel o celę ochronną
ALTER TABLE cele
DROP CONSTRAINT IF EXISTS cele_poziom_zabezpieczen_check;

ALTER TABLE cele
ADD CONSTRAINT cele_poziom_zabezpieczen_check
CHECK (poziom_zabezpieczen IN ('otwarty', 'polotwarty', 'zamkniety', 'izolatka', 'ochronna'));
--Osoba współpracująca

-- 1. Funkcja zwracająca id najlepszej celi dla danego więźnia w wybranym reżimie
CREATE OR REPLACE FUNCTION rekomenduj_cele_dla_wieznia(
    p_id_wieznia INT,
    p_poziom_zabezpieczen VARCHAR DEFAULT 'zamkniety'
)
RETURNS TABLE (
    id_celi INT,
    oznaczenie_celi TEXT,
    wolne_miejsca BIGINT,
    obecni_osadzeni BIGINT,
    obecni_wspolpracujacy BIGINT,
    priorytet_rekomendacji TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_kategoria VARCHAR(30);
BEGIN
    SELECT kategoria_ochronna INTO v_kategoria
    FROM wiezniowie
    WHERE id_wieznia = p_id_wieznia;

    RETURN QUERY
    WITH statystyki_cel AS (
        SELECT
            c.id_celi,
            (c.blok || '-' || c.numer_celi) AS oznaczenie,
            (c.pojemnosc - COUNT(p.id_przydzialu))::BIGINT AS wolne,
            COUNT(p.id_przydzialu)::BIGINT AS zajete,
            COUNT(p.id_przydzialu) FILTER (WHERE w.kategoria_ochronna = 'wspolpracujacy')::BIGINT AS wspolpr
        FROM cele c
        LEFT JOIN przydzialy_cel p ON c.id_celi = p.id_celi AND p.data_do IS NULL
        LEFT JOIN wiezniowie w ON p.id_wieznia = w.id_wieznia
        WHERE c.poziom_zabezpieczen = p_poziom_zabezpieczen
        GROUP BY c.id_celi, c.blok, c.numer_celi, c.pojemnosc
        HAVING (c.pojemnosc - COUNT(p.id_przydzialu)) > 0
    )
    SELECT
        s.id_celi,
        s.oznaczenie,
        s.wolne,
        s.zajete,
        s.wspolpr,
        CASE
            -- Dla współpracującego: najwyższy priorytet mają cele już zasiedlone, ale bez współpracującego
            WHEN v_kategoria = 'wspolpracujacy' AND s.zajete > 0 AND s.wspolpr = 0
                THEN '1 - Najwyższy (zasiedlona cela bez nadzoru)'
            WHEN v_kategoria = 'wspolpracujacy' AND s.zajete = 0
                THEN '2 - Średni (pusta cela do dalszego zasiedlenia)'
            -- Dla standardowego: najwyższy priorytet mają cele, w których jest już współpracujący
            WHEN v_kategoria = 'standardowy' AND s.wspolpr >= 1
                THEN '1 - Najwyższy (cela posiada już nadzór)'
            ELSE '3 - Niski (brak aktywnego nadzoru w celi)'
        END AS priorytet_rekomendacji
    FROM statystyki_cel s
    ORDER BY priorytet_rekomendacji ASC, s.zajete DESC, s.id_celi ASC;
END;
$$;

-- 2. Raport pokrycia nadzorem informacyjnym wszystkich zasiedlonych cel
CREATE OR REPLACE FUNCTION raport_pokrycia_cel()
RETURNS TABLE (
    blok VARCHAR,
    zasiedlone_cele BIGINT,
    cele_z_wspolpracujacym BIGINT,
    cele_bez_wspolpracujacego BIGINT,
    procent_pokrycia NUMERIC
)
LANGUAGE sql
STABLE
AS $$
    WITH stan_cel AS (
        SELECT
            c.id_celi,
            c.blok,
            COUNT(p.id_przydzialu) AS liczba_osadzonych,
            COUNT(p.id_przydzialu) FILTER (WHERE w.kategoria_ochronna = 'wspolpracujacy') AS liczba_wspolpracujacych
        FROM cele c
        JOIN przydzialy_cel p ON c.id_celi = p.id_celi AND p.data_do IS NULL
        JOIN wiezniowie w ON p.id_wieznia = w.id_wieznia
        GROUP BY c.id_celi, c.blok
    )
    SELECT
        blok,
        COUNT(*) AS zasiedlone_cele,
        COUNT(*) FILTER (WHERE liczba_wspolpracujacych >= 1) AS cele_z_wspolpracujacym,
        COUNT(*) FILTER (WHERE liczba_wspolpracujacych = 0) AS cele_bez_wspolpracujacego,
        ROUND((COUNT(*) FILTER (WHERE liczba_wspolpracujacych >= 1)::NUMERIC / NULLIF(COUNT(*), 0)) * 100, 2) AS procent_pokrycia
    FROM stan_cel
    GROUP BY blok
    ORDER BY blok;
$$;

