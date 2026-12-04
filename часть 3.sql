USE hotel_bookings;

DROP PROCEDURE IF EXISTS save_payment_stats;
DROP PROCEDURE IF EXISTS add_booking_note;
DROP PROCEDURE IF EXISTS backup_bookings;
DROP PROCEDURE IF EXISTS backup_clients;

DROP FUNCTION IF EXISTS get_hotel_bookings_cnt;
DROP FUNCTION IF EXISTS get_country_clients_cnt;

DROP TRIGGER IF EXISTS trg_booking_insert;
DROP TRIGGER IF EXISTS trg_booking_delete;

-- 1. Хранимые процедуры

CREATE TABLE IF NOT EXISTS stats_history (
    id INT AUTO_INCREMENT PRIMARY KEY,
    created_date DATE NOT NULL,
    avg_pay DECIMAL(12,2),
    sum_pay DECIMAL(12,2),
    max_pay DECIMAL(12,2),
    min_pay DECIMAL(12,2)
);

DELIMITER //

CREATE PROCEDURE save_payment_stats()
BEGIN
    DECLARE v_avg DECIMAL(12,2);
    DECLARE v_sum DECIMAL(12,2);
    DECLARE v_max DECIMAL(12,2);
    DECLARE v_min DECIMAL(12,2);

    SELECT 
        AVG(payment_amount),
        SUM(payment_amount),
        MAX(payment_amount),
        MIN(payment_amount)
    INTO v_avg, v_sum, v_max, v_min
    FROM bookings
    WHERE booking_status IN ('Подтверждено', 'Завершено');

    INSERT INTO stats_history (created_date, avg_pay, sum_pay, max_pay, min_pay)
    VALUES (CURRENT_DATE(), v_avg, v_sum, v_max, v_min);
END //

CREATE PROCEDURE add_booking_note(
    IN p_hotel VARCHAR(4),
    IN p_client VARCHAR(6),
    IN p_date DATE,
    IN p_note TEXT
)
BEGIN
    DECLARE v_full_note TEXT;
    SET v_full_note = CONCAT('[', CURRENT_DATE(), '] ', p_note);

    UPDATE bookings 
    SET notes = v_full_note
    WHERE hotel_code = p_hotel 
      AND client_code = p_client 
      AND check_in_date = p_date;
END //

DELIMITER ;

-- 2. Функции

DELIMITER //

CREATE FUNCTION get_hotel_bookings_cnt(h_code VARCHAR(4)) 
RETURNS INT
DETERMINISTIC
READS SQL DATA
BEGIN
    DECLARE res INT DEFAULT 0;
    
    SELECT COUNT(*) INTO res 
    FROM bookings 
    WHERE hotel_code = h_code;
    
    RETURN res;
END //

CREATE FUNCTION get_country_clients_cnt(c_code VARCHAR(3)) 
RETURNS INT
DETERMINISTIC
READS SQL DATA
BEGIN
    DECLARE res INT DEFAULT 0;
    
    SELECT COUNT(*) INTO res 
    FROM clients 
    WHERE country_code = c_code;
    
    RETURN res;
END //

DELIMITER ;

-- 3. Триггеры

CREATE TABLE IF NOT EXISTS hotel_stats (
    hotel_code VARCHAR(4) PRIMARY KEY,
    total_bookings INT DEFAULT 0
);

INSERT INTO hotel_stats (hotel_code, total_bookings)
SELECT hotel_code, COUNT(*) FROM bookings GROUP BY hotel_code
ON DUPLICATE KEY UPDATE total_bookings = VALUES(total_bookings);

DELIMITER //

CREATE TRIGGER trg_booking_insert
AFTER INSERT ON bookings
FOR EACH ROW
BEGIN
    INSERT INTO hotel_stats (hotel_code, total_bookings)
    VALUES (NEW.hotel_code, 1)
    ON DUPLICATE KEY UPDATE total_bookings = total_bookings + 1;
END //

CREATE TRIGGER trg_booking_delete
AFTER DELETE ON bookings
FOR EACH ROW
BEGIN
    UPDATE hotel_stats 
    SET total_bookings = GREATEST(0, total_bookings - 1)
    WHERE hotel_code = OLD.hotel_code;
END //

DELIMITER ;

-- 4. Курсоры

DELIMITER //

CREATE PROCEDURE backup_bookings()
BEGIN
    DECLARE b_hotel VARCHAR(4);
    DECLARE b_client VARCHAR(6);
    DECLARE b_in DATE;
    DECLARE b_out DATE;
    DECLARE b_status VARCHAR(20);
    DECLARE b_pay DECIMAL(12,2);
    DECLARE is_end INT DEFAULT 0;
    
    DECLARE cur_b CURSOR FOR 
        SELECT hotel_code, client_code, check_in_date, check_out_date, booking_status, payment_amount 
        FROM bookings;
        
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET is_end = 1;
    
    CREATE TABLE IF NOT EXISTS bookings_backup (
        hotel_code VARCHAR(4),
        client_code VARCHAR(6),
        check_in_date DATE,
        check_out_date DATE,
        booking_status VARCHAR(20),
        payment_amount DECIMAL(12,2)
    );
    
    TRUNCATE TABLE bookings_backup;
    
    OPEN cur_b;
    
    loop_b: LOOP
        FETCH cur_b INTO b_hotel, b_client, b_in, b_out, b_status, b_pay;
        IF is_end = 1 THEN
            LEAVE loop_b;
        END IF;
        INSERT INTO bookings_backup VALUES (b_hotel, b_client, b_in, b_out, b_status, b_pay);
    END LOOP;
    
    CLOSE cur_b;
END //

CREATE PROCEDURE backup_clients()
BEGIN
    DECLARE c_code VARCHAR(6);
    DECLARE c_name VARCHAR(150);
    DECLARE c_country VARCHAR(3);
    DECLARE is_end INT DEFAULT 0;
    
    DECLARE cur_c CURSOR FOR 
        SELECT client_code, client_full_name, country_code 
        FROM clients;
        
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET is_end = 1;
    
    CREATE TABLE IF NOT EXISTS clients_backup (
        client_code VARCHAR(6),
        client_full_name VARCHAR(150),
        country_code VARCHAR(3)
    );
    
    TRUNCATE TABLE clients_backup;
    
    OPEN cur_c;
    
    loop_c: LOOP
        FETCH cur_c INTO c_code, c_name, c_country;
        IF is_end = 1 THEN
            LEAVE loop_c;
        END IF;
        INSERT INTO clients_backup VALUES (c_code, c_name, c_country);
    END LOOP;
    
    CLOSE cur_c;
END //

DELIMITER ;

