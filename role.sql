-- =========================================================
-- 0. ZABEZPIECZENIE DOMYŚLNYCH UPRAWNIEŃ (Least Privilege)
-- =========================================================
-- Zapobiega dziedziczeniu niepożądanych praw przez grupę PUBLIC
REVOKE ALL ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;

-- =========================================================
-- 1. UTWORZENIE RÓL
-- =========================================================
-- Administrator Bazy Danych (pełne prawa, w tym DDL i zarządzanie kontami)
-- Uwaga: w PostgreSQL tylko właściciel tabeli lub SUPERUSER może modyfikować (ALTER/DROP) cudze tabele.
CREATE ROLE admin_systemu WITH NOLOGIN SUPERUSER CREATEROLE CREATEDB;

-- Role funkcyjne (grupowe)
CREATE ROLE dzial_ewidencji WITH NOLOGIN;
CREATE ROLE wychowawca WITH NOLOGIN;
CREATE ROLE funkcjonariusz_ochrony WITH NOLOGIN;
CREATE ROLE biuro_widzen WITH NOLOGIN;
CREATE ROLE dyrektor_jednostki WITH NOLOGIN;

-- Dostęp do schematu public dla wszystkich ról
GRANT USAGE ON SCHEMA public TO
    dzial_ewidencji, wychowawca, funkcjonariusz_ochrony, biuro_widzen, dyrektor_jednostki;

-- =========================================================
-- 2. NADAWANIE UPRAWNIEŃ POSZCZEGÓLNYM ROLOM
-- =========================================================

-- --- admin_systemu ---
-- Jeśli admin_systemu nie ma mieć flagi SUPERUSER, należy jawnie nadać mu prawa i uczynić go właścicielem tabel:
GRANT ALL PRIVILEGES ON SCHEMA public TO admin_systemu;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO admin_systemu;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO admin_systemu;

-- --- dzial_ewidencji ---
-- SELECT, INSERT, UPDATE na wiezniowie, wyroki, przydzialy_cel (bez DELETE)
GRANT SELECT, INSERT, UPDATE ON wiezniowie, wyroki, przydzialy_cel TO dzial_ewidencji;
GRANT SELECT ON cele TO dzial_ewidencji;
-- Prawa do sekwencji (wymagane dla INSERT przy kolumnach SERIAL)
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO dzial_ewidencji;

-- --- wychowawca ---
GRANT SELECT ON wyroki, cele, przydzialy_cel, widzenia TO wychowawca;
GRANT SELECT, INSERT ON incydenty TO wychowawca;
-- Ograniczony SELECT na wiezniowie (UWAGA: wymień wszystkie kolumny OPRÓCZ 'pesel')
GRANT SELECT (id_wieznia, numer_ewidencyjny, imie, nazwisko, data_urodzenia, status)
    ON wiezniowie TO wychowawca;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO wychowawca;

-- --- funkcjonariusz_ochrony ---
GRANT SELECT ON cele, przydzialy_cel, personel TO funkcjonariusz_ochrony;
GRANT SELECT, INSERT ON incydenty TO funkcjonariusz_ochrony;
-- Ograniczony SELECT na wiezniowie (UWAGA: wymień wszystkie kolumny OPRÓCZ 'pesel')
GRANT SELECT (id_wieznia, numer_ewidencyjny, imie, nazwisko, data_urodzenia, status)
    ON wiezniowie TO funkcjonariusz_ochrony;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO funkcjonariusz_ochrony;

-- --- biuro_widzen ---
GRANT SELECT, INSERT, UPDATE ON widzenia TO biuro_widzen;
-- Ograniczony SELECT tylko do wskazanych 5 kolumn
GRANT SELECT (id_wieznia, numer_ewidencyjny, imie, nazwisko, status)
    ON wiezniowie TO biuro_widzen;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO biuro_widzen;

-- --- dyrektor_jednostki ---
-- Tylko odczyt dla wszystkich istniejących tabel i widoków
GRANT SELECT ON ALL TABLES IN SCHEMA public TO dyrektor_jednostki;

-- Automatyczne nadawanie SELECT na przyszłe tabele i widoki tworzone przez admina
ALTER DEFAULT PRIVILEGES FOR ROLE admin_systemu IN SCHEMA public
    GRANT SELECT ON TABLES TO dyrektor_jednostki;
