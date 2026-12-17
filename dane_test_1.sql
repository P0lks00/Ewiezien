BEGIN;

-- 1. CELE
INSERT INTO cele (id_celi, blok, numer_celi, pojemnosc, poziom_zabezpieczen) VALUES
    (301, 'A', '101', 4, 'zamkniety'),
    (302, 'A', '102', 1, 'izolatka'),
    (303, 'B', '201', 4, 'zamkniety'),
    (304, 'B', '202', 4, 'zamkniety');

-- 2. WIĘŹNIOWIE
INSERT INTO wiezniowie (id_wieznia, numer_ewidencyjny, pesel, imie, nazwisko, data_urodzenia, data_przyjecia, status, kategoria_ochronna) VALUES
    (301, 'TEST/01', '90010112345', 'Jan', 'Standardowy', '1990-01-01', CURRENT_TIMESTAMP, 'osadzony', 'standardowy'),
    (302, 'TEST/02', '85020212345', 'Adam', 'Wspolpracujacy', '1985-02-02', CURRENT_TIMESTAMP, 'osadzony', 'wspolpracujacy'),
    (303, 'TEST/03', '80030312345', 'Piotr', 'Izolowany', '1980-03-03', CURRENT_TIMESTAMP, 'osadzony', 'standardowy'),
    (304, 'TEST/04', '75040412345', 'Marek', 'Zwolniony', '1975-04-04', CURRENT_TIMESTAMP, 'zwolniony', 'standardowy'),
    (305, 'TEST/05', '95050512345', 'Ewa', 'Limitowana', '1995-05-05', CURRENT_TIMESTAMP, 'osadzony', 'standardowy');

-- 3. PRZYDZIAŁY
INSERT INTO przydzialy_cel (id_przydzialu, id_wieznia, id_celi, data_od, data_do) VALUES
    (301, 301, 301, CURRENT_TIMESTAMP - INTERVAL '10 days', NULL),
    (302, 302, 304, CURRENT_TIMESTAMP - INTERVAL '10 days', NULL),
    (303, 303, 302, CURRENT_TIMESTAMP - INTERVAL '5 days', NULL);

-- 4. WYROKI
INSERT INTO wyroki (id_wyroku, id_wieznia, sygnatura_akt, sad, artykul_kk, data_rozpoczecia, planowana_data_zakonczenia, rzeczywista_data_zakonczenia) VALUES
    (301, 301, 'SYG/1', 'Sąd A', 'art 1', CURRENT_DATE, CURRENT_DATE + INTERVAL '30 days', NULL),
    (302, 302, 'SYG/2', 'Sąd B', 'art 2', CURRENT_DATE - INTERVAL '1 year', CURRENT_DATE - INTERVAL '10 days', CURRENT_DATE - INTERVAL '10 days'),
    (303, 303, 'SYG/3', 'Sąd C', 'art 3', CURRENT_DATE, CURRENT_DATE + INTERVAL '365 days', NULL);

-- 5. WIDZENIA
INSERT INTO widzenia (id_widzenia, id_wieznia, imie_odwiedzajacego, nazwisko_odwiedzajacego, relacja, data_widzenia, czas_trwania_min) VALUES
    (301, 305, 'Anna', 'Kowalska', 'rodzina', CURRENT_TIMESTAMP - INTERVAL '1 day', 60),
    (302, 305, 'Anna', 'Kowalska', 'rodzina', CURRENT_TIMESTAMP - INTERVAL '2 days', 60),
    (303, 305, 'Anna', 'Kowalska', 'rodzina', CURRENT_TIMESTAMP - INTERVAL '3 days', 60);

-- 6. INCYDENTY (Z wydłużonymi opisami, aby przejść chk_incydenty_opis_dlugosc)
INSERT INTO incydenty (id_incydentu, id_wieznia, id_funkcjonariusza, data_zdarzenia, typ, opis) VALUES
    (301, 301, 1, CURRENT_TIMESTAMP, 'nagroda', 'Wzorowe zachowanie podczas prac porządkowych na terenie oddziału.'),
    (302, 301, 1, CURRENT_TIMESTAMP, 'nagroda', 'Aktywne uczestnictwo w programie resocjalizacyjnym i warsztatach.'),
    (303, 301, 1, CURRENT_TIMESTAMP, 'bojka', 'Udział w bójce grupowej na świetlicy, wymagająca interwencji służby.'),
    (304, 302, 1, CURRENT_TIMESTAMP, 'bojka', 'Gwałtowna kłótnia z innym osadzonym zakończona szarpaniną.'),
    (305, 302, 1, CURRENT_TIMESTAMP, 'kontrabanda', 'Znalezienie niedozwolonych przedmiotów podczas rutynowej kontroli celi.'),
    (306, 302, 1, CURRENT_TIMESTAMP, 'proba_ucieczki', 'Próba uszkodzenia krat w oknie celi w celu ucieczki z zakładu.');

COMMIT;
