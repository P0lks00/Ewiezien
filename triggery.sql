-- ============================================================================
-- TRIGGER 1 & 2: Blokada operacji dla nieaktywnych osadzonych
-- (BEFORE INSERT na przydzialy_cel oraz widzenia)
-- ============================================================================
CREATE OR REPLACE FUNCTION fn_sprawdz_aktywny_status_wieznia()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_status VARCHAR(20);
BEGIN
    SELECT status INTO v_status
    FROM wiezniowie
    WHERE id_wieznia = NEW.id_wieznia;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Więzień o id % nie istnieje.', NEW.id_wieznia;
    END IF;

    IF v_status <> 'osadzony' THEN
        RAISE EXCEPTION 'Operacja zablokowana: więzień (id=%) ma status "%", wymagany status to "osadzony".',
            NEW.id_wieznia, v_status;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_01_przydzialy_sprawdz_status ON przydzialy_cel;
CREATE TRIGGER trg_01_przydzialy_sprawdz_status
BEFORE INSERT ON przydzialy_cel
FOR EACH ROW
EXECUTE FUNCTION fn_sprawdz_aktywny_status_wieznia();

DROP TRIGGER IF EXISTS trg_01_widzenia_sprawdz_status ON widzenia;
CREATE TRIGGER trg_01_widzenia_sprawdz_status
BEFORE INSERT ON widzenia
FOR EACH ROW
EXECUTE FUNCTION fn_sprawdz_aktywny_status_wieznia();


-- ============================================================================
-- TRIGGER 3: Automatyczne przeniesienie (zamknięcie poprzedniej celi przy nowej)
-- (BEFORE INSERT na przydzialy_cel)
-- ============================================================================
CREATE OR REPLACE FUNCTION fn_auto_zamknij_poprzednia_cele()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    -- Jeśli wstawiany jest nowy aktywny przydział (data_do IS NULL),
    -- domykamy dotychczasowy aktywny przydział tego samego więźnia zachowując ciągłość dat
    IF NEW.data_do IS NULL THEN
        UPDATE przydzialy_cel
        SET data_do = NEW.data_od
        WHERE id_wieznia = NEW.id_wieznia
          AND data_do IS NULL;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_02_przydzialy_auto_zamknij_poprzednia ON przydzialy_cel;
CREATE TRIGGER trg_02_przydzialy_auto_zamknij_poprzednia
BEFORE INSERT ON przydzialy_cel
FOR EACH ROW
EXECUTE FUNCTION fn_auto_zamknij_poprzednia_cele();


-- ============================================================================
-- TRIGGER 4: Weryfikacja pojemności celi z blokadą współbieżności FOR UPDATE
-- (BEFORE INSERT OR UPDATE na przydzialy_cel)
-- ============================================================================
CREATE OR REPLACE FUNCTION fn_weryfikuj_pojemnosc_celi()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_pojemnosc INT;
    v_zajete INT;
BEGIN
    -- Sprawdzamy tylko gdy przydział ma być aktywny (data_do IS NULL)
    IF NEW.data_do IS NULL THEN
        -- Blokada wiersza celi chroniąca przed równoczesnym przydzieleniem ostatniego miejsca
        SELECT pojemnosc INTO v_pojemnosc
        FROM cele
        WHERE id_celi = NEW.id_celi
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Docelowa cela (id=%) nie istnieje.', NEW.id_celi;
        END IF;

        SELECT COUNT(*) INTO v_zajete
        FROM przydzialy_cel
        WHERE id_celi = NEW.id_celi
          AND data_do IS NULL
          AND (TG_OP = 'INSERT' OR id_przydzialu <> NEW.id_przydzialu);

        IF v_zajete >= v_pojemnosc THEN
            RAISE EXCEPTION 'Brak wolnych miejsc w celi id=% (zajęte: %, pojemność: %).',
                NEW.id_celi, v_zajete, v_pojemnosc;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_03_przydzialy_weryfikuj_pojemnosc ON przydzialy_cel;
CREATE TRIGGER trg_03_przydzialy_weryfikuj_pojemnosc
BEFORE INSERT OR UPDATE ON przydzialy_cel
FOR EACH ROW
EXECUTE FUNCTION fn_weryfikuj_pojemnosc_celi();


-- ============================================================================
-- TRIGGER 5: Automatyczne zamykanie zakwaterowania przy zmianie statusu więźnia
-- (AFTER UPDATE OF status na wiezniowie)
-- ============================================================================
CREATE OR REPLACE FUNCTION fn_zamknij_cele_po_zmianie_statusu()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.status = 'osadzony'
       AND NEW.status IN ('zwolniony', 'przeniesiony', 'zbiegly', 'zmarly') THEN
        UPDATE przydzialy_cel
        SET data_do = CURRENT_TIMESTAMP
        WHERE id_wieznia = NEW.id_wieznia
          AND data_do IS NULL;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_wiezniowie_zamknij_cele ON wiezniowie;
CREATE TRIGGER trg_wiezniowie_zamknij_cele
AFTER UPDATE OF status ON wiezniowie
FOR EACH ROW
EXECUTE FUNCTION fn_zamknij_cele_po_zmianie_statusu();


-- ============================================================================
-- TRIGGER 6: Automatyczne domykanie wyroków i zmiana statusu na 'zwolniony'
-- (AFTER UPDATE OF rzeczywista_data_zakonczenia na wyroki)
-- ============================================================================
CREATE OR REPLACE FUNCTION fn_auto_zwolnienie_po_wyroku()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_aktywne_wyroki INT;
BEGIN
    -- Reagujemy tylko wtedy, gdy wpisano rzeczywistą datę zakończenia wyroku
    IF NEW.rzeczywista_data_zakonczenia IS NOT NULL
       AND (OLD.rzeczywista_data_zakonczenia IS NULL OR OLD.rzeczywista_data_zakonczenia IS DISTINCT FROM NEW.rzeczywista_data_zakonczenia) THEN

        SELECT COUNT(*) INTO v_aktywne_wyroki
        FROM wyroki
        WHERE id_wieznia = NEW.id_wieznia
          AND rzeczywista_data_zakonczenia IS NULL;

        -- Brak innych aktywnych wyroków -> zwolnienie więźnia (kaskadowo zwolni też celę)
        IF v_aktywne_wyroki = 0 THEN
            UPDATE wiezniowie
            SET status = 'zwolniony'
            WHERE id_wieznia = NEW.id_wieznia
              AND status = 'osadzony';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_wyroki_auto_zwolnienie ON wyroki;
CREATE TRIGGER trg_wyroki_auto_zwolnienie
AFTER UPDATE OF rzeczywista_data_zakonczenia ON wyroki
FOR EACH ROW
EXECUTE FUNCTION fn_auto_zwolnienie_po_wyroku();


-- ============================================================================
-- TRIGGER 7: Restrykcje bezpieczeństwa dla izolatek przy widzeniach
-- (BEFORE INSERT na widzenia)
-- ============================================================================
CREATE OR REPLACE FUNCTION fn_restrykcje_widzen_izolatka()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_poziom_zab VARCHAR(20);
BEGIN
    SELECT c.poziom_zabezpieczen INTO v_poziom_zab
    FROM przydzialy_cel p
    JOIN cele c ON p.id_celi = c.id_celi
    WHERE p.id_wieznia = NEW.id_wieznia
      AND p.data_do IS NULL;

    IF v_poziom_zab = 'izolatka' THEN
        IF NEW.relacja IS NULL OR LOWER(NEW.relacja) NOT IN ('adwokat', 'kurator') THEN
            RAISE EXCEPTION 'Więzień (id=%) przebywa w izolatce — dozwolone są wyłącznie widzenia z adwokatem lub kuratorem.',
                NEW.id_wieznia;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_02_widzenia_izolatka ON widzenia;
CREATE TRIGGER trg_02_widzenia_izolatka
BEFORE INSERT ON widzenia
FOR EACH ROW
EXECUTE FUNCTION fn_restrykcje_widzen_izolatka();
--============================================================================
--Osoba współpracująca
--============================================================================



CREATE OR REPLACE FUNCTION fn_optymalizuj_dystrybucje_wspolpracujacych()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_kategoria VARCHAR(30);
    v_poziom_zab VARCHAR(20);
    v_wspolpracujacy_w_celi INT;
    v_niepokryte_cele INT;
    v_dostepne_cele_z_nadzorem INT;
BEGIN
    IF NEW.data_do IS NULL THEN
        SELECT kategoria_ochronna INTO v_kategoria
        FROM wiezniowie
        WHERE id_wieznia = NEW.id_wieznia;

        SELECT poziom_zabezpieczen INTO v_poziom_zab
        FROM cele
        WHERE id_celi = NEW.id_celi;

        -- Pomijamy izolatki
        IF v_poziom_zab = 'izolatka' THEN
            RETURN NEW;
        END IF;

        -- Ilu współpracujących jest już w docelowej celi
        SELECT COUNT(*) INTO v_wspolpracujacy_w_celi
        FROM przydzialy_cel p
        JOIN wiezniowie w ON p.id_wieznia = w.id_wieznia
        WHERE p.id_celi = NEW.id_celi
          AND p.data_do IS NULL
          AND p.id_wieznia <> NEW.id_wieznia
          AND w.kategoria_ochronna = 'wspolpracujacy';

        -- SCENARIUSZ A: Kwaterujemy osobę współpracującą
        IF v_kategoria = 'wspolpracujacy' AND v_wspolpracujacy_w_celi > 0 THEN
            -- Sprawdzamy, czy są inne zamieszkane cele tego samego typu bez żadnego współpracującego
            SELECT COUNT(*) INTO v_niepokryte_cele
            FROM cele c
            WHERE c.poziom_zabezpieczen = v_poziom_zab
              AND c.id_celi <> NEW.id_celi
              -- Cela ma co najmniej 1 osadzonego, ale mniej niż pojemność
              AND (SELECT COUNT(*) FROM przydzialy_cel p WHERE p.id_celi = c.id_celi AND p.data_do IS NULL) BETWEEN 1 AND (c.pojemnosc - 1)
              -- W celi nie ma jeszcze współpracującego
              AND NOT EXISTS (
                  SELECT 1
                  FROM przydzialy_cel p
                  JOIN wiezniowie w ON p.id_wieznia = w.id_wieznia
                  WHERE p.id_celi = c.id_celi
                    AND p.data_do IS NULL
                    AND w.kategoria_ochronna = 'wspolpracujacy'
              );

            IF v_niepokryte_cele > 0 THEN
                RAISE EXCEPTION 'Nieoptymalny przydział: w celi id=% jest już osadzony współpracujący, a w systemie istnieje % innych zasiedlonych cel (poziom: %) bez nadzoru informacyjnego.',
                    NEW.id_celi, v_niepokryte_cele, v_poziom_zab;
            END IF;
        END IF;

        -- SCENARIUSZ B: Kwaterujemy osobę standardową do celi bez współpracującego
        IF v_kategoria = 'standardowy' AND v_wspolpracujacy_w_celi = 0 THEN
            -- Sprawdzamy, czy istnieje wolne miejsce w celi tego samego poziomu, gdzie współpracujący już jest
            SELECT COUNT(*) INTO v_dostepne_cele_z_nadzorem
            FROM cele c
            WHERE c.poziom_zabezpieczen = v_poziom_zab
              AND c.id_celi <> NEW.id_celi
              AND (SELECT COUNT(*) FROM przydzialy_cel p WHERE p.id_celi = c.id_celi AND p.data_do IS NULL) < c.pojemnosc
              AND EXISTS (
                  SELECT 1
                  FROM przydzialy_cel p
                  JOIN wiezniowie w ON p.id_wieznia = w.id_wieznia
                  WHERE p.id_celi = c.id_celi
                    AND p.data_do IS NULL
                    AND w.kategoria_ochronna = 'wspolpracujacy'
              );

            IF v_dostepne_cele_z_nadzorem > 0 THEN
                RAISE EXCEPTION 'Nieoptymalny przydział: cela id=% nie posiada osadzonego współpracującego, a dostępnych jest % innych cel (poziom: %) z aktywnym nadzorem.',
                    NEW.id_celi, v_dostepne_cele_z_nadzorem, v_poziom_zab;
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_04_przydzialy_optymalizacja_nadzoru ON przydzialy_cel;
CREATE TRIGGER trg_04_przydzialy_optymalizacja_nadzoru
BEFORE INSERT OR UPDATE ON przydzialy_cel
FOR EACH ROW
EXECUTE FUNCTION fn_optymalizuj_dystrybucje_wspolpracujacych();
CREATE OR REPLACE FUNCTION fn_alert_utraty_nadzoru_celi()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_kategoria VARCHAR(30);
    v_pozostali_osadzeni INT;
    v_pozostali_wspolpracujacy INT;
    v_oznaczenie_celi TEXT;
BEGIN
    -- Reagujemy w momencie zamknięcia przydziału (data_do zmienia się z NULL na datę)
    IF OLD.data_do IS NULL AND NEW.data_do IS NOT NULL THEN
        SELECT kategoria_ochronna INTO v_kategoria
        FROM wiezniowie
        WHERE id_wieznia = NEW.id_wieznia;

        IF v_kategoria = 'wspolpracujacy' THEN
            SELECT
                COUNT(*),
                COUNT(*) FILTER (WHERE w.kategoria_ochronna = 'wspolpracujacy')
            INTO v_pozostali_osadzeni, v_pozostali_wspolpracujacy
            FROM przydzialy_cel p
            JOIN wiezniowie w ON p.id_wieznia = w.id_wieznia
            WHERE p.id_celi = NEW.id_celi
              AND p.data_do IS NULL;

            IF v_pozostali_osadzeni > 0 AND v_pozostali_wspolpracujacy = 0 THEN
                SELECT blok || '-' || numer_celi INTO v_oznaczenie_celi
                FROM cele
                WHERE id_celi = NEW.id_celi;

                RAISE WARNING 'ALERT KWATERUNKOWY: Cela % (id=%) straciła osadzonego współpracującego (pozostało % osadzonych bez pokrycia). Zalecana relokacja.',
                    v_oznaczenie_celi, NEW.id_celi, v_pozostali_osadzeni;
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_przydzialy_alert_nadzoru ON przydzialy_cel;
CREATE TRIGGER trg_przydzialy_alert_nadzoru
AFTER UPDATE OF data_do ON przydzialy_cel
FOR EACH ROW
EXECUTE FUNCTION fn_alert_utraty_nadzoru_celi();
