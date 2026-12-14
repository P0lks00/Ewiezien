BEGIN;

-- ----------------------------------------------------------------------------
-- wiezniowie oraz wyroki
-- ----------------------------------------------------------------------------

ALTER TABLE wiezniowie
    ADD CONSTRAINT chk_wiezniowie_numer_ewid_niepusty
        CHECK (length(trim(numer_ewidencyjny)) > 0),
    ADD CONSTRAINT chk_wiezniowie_imie_niepuste
        CHECK (length(trim(imie)) > 0),
    ADD CONSTRAINT chk_wiezniowie_nazwisko_niepuste
        CHECK (length(trim(nazwisko)) > 0),
    ADD CONSTRAINT chk_wiezniowie_pesel_format
        CHECK (pesel IS NULL OR pesel ~ '^[0-9]{11}$'),
    ADD CONSTRAINT chk_wiezniowie_wiek_min_17
        CHECK (data_urodzenia <= CURRENT_DATE - INTERVAL '17 years'),
    ADD CONSTRAINT chk_wiezniowie_przyjecie_po_urodzeniu
        CHECK (data_przyjecia::date >= data_urodzenia),
    ADD CONSTRAINT chk_wiezniowie_status_slownik
        CHECK (status IN ('osadzony', 'zwolniony', 'przeniesiony', 'zbiegly', 'zmarly'));

ALTER TABLE wyroki
    ADD CONSTRAINT chk_wyroki_sygnatura_niepusta
        CHECK (length(trim(sygnatura_akt)) > 0),
    ADD CONSTRAINT chk_wyroki_sad_niepusty
        CHECK (length(trim(sad)) > 0),
    ADD CONSTRAINT chk_wyroki_artykul_niepusty
        CHECK (length(trim(artykul_kk)) > 0),
    ADD CONSTRAINT chk_wyroki_planowany_koniec
        CHECK (planowana_data_zakonczenia >= data_rozpoczecia),
    ADD CONSTRAINT chk_wyroki_rzeczywisty_koniec
        CHECK (rzeczywista_data_zakonczenia IS NULL OR rzeczywista_data_zakonczenia >= data_rozpoczecia);

-- ----------------------------------------------------------------------------
-- cele oraz przydzialy_cel
-- ----------------------------------------------------------------------------

ALTER TABLE cele
    ADD CONSTRAINT chk_cele_blok_niepusty
        CHECK (length(trim(blok)) > 0),
    ADD CONSTRAINT chk_cele_numer_niepusty
        CHECK (length(trim(numer_celi)) > 0),
    ADD CONSTRAINT chk_cele_pojemnosc_zakres
        CHECK (pojemnosc > 0 AND pojemnosc <= 20),
    ADD CONSTRAINT chk_cele_poziom_zabezpieczen
        CHECK (poziom_zabezpieczen IN ('otwarty', 'polotwarty', 'zamkniety', 'izolatka'));

ALTER TABLE przydzialy_cel
    ADD CONSTRAINT chk_przydzialy_chronologia
        CHECK (data_do IS NULL OR data_do > data_od);

-- Indeks częściowy: maksymalnie jeden aktywny przydział celi na osadzonego
CREATE UNIQUE INDEX idx_jeden_aktywny_przydzial
    ON przydzialy_cel (id_wieznia)
    WHERE data_do IS NULL;

-- ----------------------------------------------------------------------------
-- personel, incydenty oraz widzenia
-- ----------------------------------------------------------------------------

ALTER TABLE personel
    ADD CONSTRAINT chk_personel_numer_niepusty
        CHECK (length(trim(numer_sluzbowy)) > 0),
    ADD CONSTRAINT chk_personel_imie_niepuste
        CHECK (length(trim(imie)) > 0),
    ADD CONSTRAINT chk_personel_nazwisko_niepuste
        CHECK (length(trim(nazwisko)) > 0);

ALTER TABLE incydenty
    ADD CONSTRAINT chk_incydenty_typ_slownik
        CHECK (typ IN ('bojka', 'kontrabanda', 'proba_ucieczki', 'nagroda', 'inne')),
    ADD CONSTRAINT chk_incydenty_opis_dlugosc
        CHECK (length(trim(opis)) >= 5);

ALTER TABLE widzenia
    ADD CONSTRAINT chk_widzenia_imie_niepuste
        CHECK (length(trim(imie_odwiedzajacego)) > 0),
    ADD CONSTRAINT chk_widzenia_nazwisko_niepuste
        CHECK (length(trim(nazwisko_odwiedzajacego)) > 0),
    ADD CONSTRAINT chk_widzenia_czas_trwania
        CHECK (czas_trwania_min > 0 AND czas_trwania_min <= 240);

COMMIT;