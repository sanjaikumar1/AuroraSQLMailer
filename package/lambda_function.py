import os
import psycopg2
import boto3
import json
from email.mime.multipart import MIMEMultipart
from email.mime.text import MIMEText
def lambda_handler(event, context):
	secret_name = os.environ['DB_SECRET_NAME']
	region_name = os.environ['MY_AWS_REGION']
	session = boto3.session.Session()
	client = session.client(service_name='secretsmanager', region_name=region_name)
	secret_value = client.get_secret_value(SecretId=secret_name)
	#secret = eval(secret_value['SecretString'])
	secret = json.loads(secret_value['SecretString'])
	conn = psycopg2.connect(host=secret['host'],port=secret['port'],database=secret['dbname'],user=secret['username'],password=secret['password'])
	sql = """
SELECT
schemaname || '.' || relname AS table_name,
pg_size_pretty(pg_total_relation_size(schemaname || '.' || relname)) AS total_size
FROM
pg_stat_user_tables
WHERE
(schemaname = 'public' AND relname IN ('users', 'products'))
OR (schemaname = 'sales' AND relname = 'transactions')
ORDER BY
pg_total_relation_size(schemaname || '.' || relname) DESC;
"""
	cur = conn.cursor()
	cur.execute(sql)
	rows = cur.fetchall()
	cur.close()
	conn.close()
	html = "<h3>Aurora Daily Table Size Report</h3><table border='1'><tr><th>Table</th><th>Total Size</th></tr>"
	for row in rows:
		html += f"<tr><td>{row[0]}</td><td>{row[1]}</td></tr>"
	html += "</table>"
	ses = boto3.client('ses', region_name=region_name)
	sender = os.environ['SENDER_EMAIL']
	recipients = os.environ['RECIPIENT_EMAILS'].split(',')
	msg = MIMEMultipart('alternative')
	msg['Subject'] = "Aurora PostgreSQL Daily Table Size Report"
	msg['From'] = sender
	msg['To'] = ", ".join(recipients)
	part = MIMEText(html, 'html')
	msg.attach(part)
	ses.send_raw_email(Source=sender,Destinations=recipients,RawMessage={'Data': msg.as_string()})
	return {'status': 'OK'}