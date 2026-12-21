CALL fs.materialize('customer_features', 2, DATE '2011-12-01');

SELECT * FROM fs.get_online_features('customer_features', 2, '12748.0');
