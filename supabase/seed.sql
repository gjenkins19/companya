SET session_replication_role = replica;

--
-- PostgreSQL database dump
--

-- \restrict hKapxKaMH7w8QUltC6WC5uwqGYxrc9PM87u4LdgQKgK6fjXz7EAL9OlVoarqf0W

-- Dumped from database version 17.12
-- Dumped by pg_dump version 17.12

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Data for Name: inventory_items; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO "public"."inventory_items" ("id", "sku", "name", "description", "total_qty", "broken_qty", "issue_description", "retail_price", "unit_price", "image_url", "info_url", "active", "created_at") VALUES
	('6cd20eff-15ef-43ad-a5a6-a4eda528c085', 'AUD-MIX-SQ5', 'Allen & Heath SQ-5 48-Channel Digital Mixer', '48-channel 96kHz digital mixer with motorized faders and onboard mic preamps.', 1, 0, NULL, 3799.00, 189.95, 'https://www.allen-heath.com/content/uploads/2023/05/SQ-5-High-Front-2048x1365.jpg.webp', 'https://www.allen-heath.com/hardware/sq/sq-5/', true, '2026-12-25 21:16:07.208511+00'),
	('d7420f88-0255-4254-b956-5de583eb4947', 'AUD-MIX-LV12', 'Harbinger LV12 12-Channel Analog Mixer with Bluetooth', '12-channel analog mixer with Bluetooth audio streaming.', 1, 0, NULL, 199.99, 10.00, 'https://harbingeraudio.com/wp-content/uploads/2023/09/Harbinger-LV12-1500000337833-ANGLE-RT.jpg', 'https://harbingeraudio.com/dp/lv12-12-channel-mixer-with-bluetooth/', true, '2026-12-25 21:16:07.208511+00'),
	('f8278486-b0f5-474d-ae76-8036fd0e614e', 'AUD-MIX-LV7', 'Harbinger LV7 7-Channel Analog Mixer with Bluetooth', 'Compact 7-channel analog mixer with Bluetooth audio streaming.', 1, 0, NULL, 99.99, 5.00, 'https://harbingeraudio.com/wp-content/uploads/2023/09/Harbinger-LV7-1500000337831-ANGLE-RT.jpg', 'https://harbingeraudio.com/dp/lv7-7-channel-mixer-with-bluetooth/', true, '2026-12-25 21:16:07.208511+00'),
	('186d41a6-bc0b-4756-9bf3-810443b5c94b', 'AUD-MIX-UI12', 'Soundcraft Ui12 12-Channel Digital Mixer', 'Compact 12-channel remote-controlled digital mixer with built-in Wi-Fi, 4 XLR/TRS combo inputs, 4 XLR mic inputs, Lexicon FX, and dbx feedback suppression.', 1, 0, NULL, 489.00, 24.45, 'https://adn.harmanpro.com/product_attachments/product_attachments/3154_1729006582/ui12-hero_x_large_2x.webp', 'https://www.soundcraft.com/en-US/products/ui12/1001', true, '2026-12-25 21:16:07.208511+00'),
	('f837c449-0c6f-4839-8591-6408b4162c23', 'AUD-MIX-UI24R', 'Soundcraft Ui24R 24-Channel Digital Mixer', 'Rack-mountable 24-channel remote-controlled digital mixer and multi-track USB recorder with 20 Studer mic preamps and dual-band Wi-Fi.', 1, 0, NULL, 1499.00, 74.95, 'https://adn.harmanpro.com/productattachment/4564/product_attachment/vert_medium_2x-45211d09d4d39dd97c64968a950d03cc.webp', 'https://www.soundcraft.com/en-US/products/ui24r', true, '2026-12-25 21:16:07.208511+00'),
	('9b8b5e35-994b-4a89-bc41-e991534e419b', 'AUD-MIC-WL', 'Wireless Handheld Mic Kit', 'Dual-channel UHF receiver with two handheld mics.', 8, 0, NULL, NULL, 65.00, NULL, NULL, true, '2026-12-25 21:16:07.208511+00'),
	('d44e9148-bac1-4f64-9517-4252f4774aed', 'AUD-STN-GFWID', 'Gator Frameworks GFW-ID-SPKR ID Series Lift-Assisted Speaker Stand', '2x Lightweight 13 lb aluminum tripod speaker stands (60 lb capacity) with Lift-EEZ piston assist, 48"–75" height adjustment, leveling third leg for uneven surfaces, and 35mm sliding adapter.', 1, 0, NULL, 439.99, 22.00, 'https://media.sweetwater.com/m/products/image/b5897496c1Ogvthn88vfHQ9eueyBQzvgZhunMbDp.jpg?ha=b5897496c186ee5d6c0a9bcb9fff3eab0f87819f&quality=82&width=1000', 'https://gatorco.com/product/gfw-id-spkr/', true, '2026-12-25 21:16:07.208511+00'),
	('86a37dab-48f4-4169-8c00-873a71c77f41', 'AUD-STN-SPS502', 'Proline SPS502 Speaker Stand 2-Pack with Carry Bag', 'Pair of steel tripod speaker stands with aluminum center shafts, 120 lb capacity per stand, 3.5'' to 6'' adjustable height (11 locking-pin holes), and padded carry bag.', 1, 0, NULL, 159.99, 8.00, 'https://media.sweetwater.com/api/i/version-5a489fb5f7b53a1dc6c138d389068ed9a26356d1__q-82__w-750__hmac-4b512fa5ceb24f02c68e89fb9ded3de6fb3b39d4/images/closeup/750-SSP7900_detail1.jpg', 'https://prolinestands.com/sps502-speaker-stand-two-pack/', true, '2026-12-25 21:16:07.208511+00'),
	('3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12', 'Powered PA Speaker (12")', 'Active 1,000W speaker with tripod stand and XLR cable.', 12, 0, NULL, NULL, 55.00, NULL, NULL, true, '2026-12-25 21:16:07.208511+00'),
	('49f0aed3-5425-4b60-bf73-44f5b894320e', 'AUD-SPK-CP12', 'QSC CP12 Loudspeaker', 'QSC CP12 Loudspeaker', 5, 0, NULL, 649.99, 32.50, 'https://www.qscaudio.com/uploads/pics/cp12_carousel1_01.png', 'https://www.qscaudio.com/solutions-products/loudspeakers/portable/powered/portable-pa/cp-series/cp12/', true, '2026-12-25 21:16:07.208511+00'),
	('9059a946-4dc8-451b-868e-274ece88fe81', 'AUD-SPK-K12.2', 'QSC K12.2 Loudspeaker', 'QSC K12.2 Loudspeaker', 4, 0, NULL, 899.99, 45.00, 'https://www.qscaudio.com/fileadmin/images/hero/rebrand2024/spk/k2/K12_2_Hero_Angles_01_1250x615.png', 'https://www.qscaudio.com/solutions-products/loudspeakers/portable/powered/portable-pa/k2-series/k122/', true, '2026-12-25 21:16:07.208511+00'),
	('235d6ed4-6559-467c-8f41-809a64c0101f', 'AUD-SPK-KS118', 'QSC KS118 Sub Woofer', 'QSC KS118 Sub Woofer', 8, 0, NULL, 2199.99, 110.00, 'https://www.qscaudio.com/uploads/pics/01_01.png', 'https://www.qscaudio.com/products-solutions/loudspeakers/portable/powered/subwoofers/ks-series/ks118/', true, '2026-12-25 21:16:07.208511+00'),
	('ab35ab1c-a7e8-4dc8-97a6-2fc18aa7d08e', 'AV-PROJ-4K', '4K Laser Projector', '6,000-lumen laser projector with HDMI & SDI inputs.', 6, 0, NULL, NULL, 175.00, NULL, NULL, true, '2026-12-25 21:16:07.208511+00'),
	('82233cf3-4131-4fe7-a7b6-99d6aeb9366f', 'AV-SCRN-120', '120" Fast-Fold Screen', 'Portable front/rear projection screen with frame kit.', 4, 0, NULL, NULL, 85.00, NULL, NULL, true, '2026-12-25 21:16:07.208511+00'),
	('b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR', 'LED Uplight Bar', 'RGBWA+UV battery-powered wireless uplight.', 16, 0, NULL, NULL, 25.00, NULL, NULL, true, '2026-12-25 21:16:07.208511+00'),
	('5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20', '20A Power Distribution Box', 'Portable event power distro with surge protection.', 10, 0, NULL, NULL, 40.00, NULL, NULL, true, '2026-12-25 21:16:07.208511+00');


--
-- Data for Name: inventory_units; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO "public"."inventory_units" ("id", "inventory_item_id", "asset_tag", "serial_number", "qr_code", "status", "issue_description", "notes", "created_at", "updated_at") VALUES
	('3916c1d8-4822-4be5-b404-95f3627ea051', '9b8b5e35-994b-4a89-bc41-e991534e419b', 'AUD-MIC-WL-001', NULL, 'AUD-MIC-WL-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('bdfc7f68-062a-4cc5-835b-d7087150b5cd', '9b8b5e35-994b-4a89-bc41-e991534e419b', 'AUD-MIC-WL-002', NULL, 'AUD-MIC-WL-002', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('94861819-c6d7-403d-a13f-f994d57be7c5', '9b8b5e35-994b-4a89-bc41-e991534e419b', 'AUD-MIC-WL-003', NULL, 'AUD-MIC-WL-003', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('1a62f5d7-6a67-4952-a09e-99dbc693cde8', '9b8b5e35-994b-4a89-bc41-e991534e419b', 'AUD-MIC-WL-004', NULL, 'AUD-MIC-WL-004', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('3cc69f66-b024-40db-b485-1b41cc00b407', '9b8b5e35-994b-4a89-bc41-e991534e419b', 'AUD-MIC-WL-005', NULL, 'AUD-MIC-WL-005', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('b07a09a8-baa4-4f34-aa52-d8c7cfdacf6b', '9b8b5e35-994b-4a89-bc41-e991534e419b', 'AUD-MIC-WL-006', NULL, 'AUD-MIC-WL-006', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('7bec4771-a8e4-4dc1-8c0f-56f927c7cc8c', '9b8b5e35-994b-4a89-bc41-e991534e419b', 'AUD-MIC-WL-007', NULL, 'AUD-MIC-WL-007', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('855c54de-913d-48d8-bb8e-725b5a078a20', '9b8b5e35-994b-4a89-bc41-e991534e419b', 'AUD-MIC-WL-008', NULL, 'AUD-MIC-WL-008', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('54e4a638-8d19-423e-b3bf-ac9c537fe873', 'd7420f88-0255-4254-b956-5de583eb4947', 'AUD-MIX-LV12-001', NULL, 'AUD-MIX-LV12-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('9604ff4e-cb68-48a7-b0e2-7d26c7683f37', 'f8278486-b0f5-474d-ae76-8036fd0e614e', 'AUD-MIX-LV7-001', NULL, 'AUD-MIX-LV7-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('f5e937c5-50b7-4967-aabb-435bf04d5e08', '6cd20eff-15ef-43ad-a5a6-a4eda528c085', 'AUD-MIX-SQ5-001', NULL, 'AUD-MIX-SQ5-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('79b3cfca-736b-444a-805c-b2416ec3b38e', '186d41a6-bc0b-4756-9bf3-810443b5c94b', 'AUD-MIX-UI12-001', NULL, 'AUD-MIX-UI12-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('c5f02066-3598-4b4a-9d58-8b0695f7dfea', 'f837c449-0c6f-4839-8591-6408b4162c23', 'AUD-MIX-UI24R-001', NULL, 'AUD-MIX-UI24R-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('efa495f8-d066-429f-b826-c5032036ab6a', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-001', NULL, 'AUD-SPK-12-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('03c87e4c-ad8c-4078-a60b-4e80fd2d313b', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-002', NULL, 'AUD-SPK-12-002', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('1e782099-1ed1-4f0b-a66f-2f486e6c4b25', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-003', NULL, 'AUD-SPK-12-003', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('382259d2-3876-4106-9dad-3e4053965c47', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-004', NULL, 'AUD-SPK-12-004', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('752c41b4-c51c-4d21-9b69-de9d872bef0f', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-005', NULL, 'AUD-SPK-12-005', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('3e689c96-9235-455a-9e45-c865f8979931', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-006', NULL, 'AUD-SPK-12-006', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('ce1207ce-ead1-4e6b-aa8c-4f9089bb8015', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-007', NULL, 'AUD-SPK-12-007', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('fb772a96-29cb-4496-b65e-19d566916954', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-008', NULL, 'AUD-SPK-12-008', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('91a9b61b-ffc9-4940-b974-0036191688b5', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-009', NULL, 'AUD-SPK-12-009', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('f27d4e22-0832-4503-b1c0-6d734511da14', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-010', NULL, 'AUD-SPK-12-010', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('4d7d1bbd-d8e1-475e-8bd6-01248471a39b', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-011', NULL, 'AUD-SPK-12-011', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('ee9092a0-7b0f-431a-97f7-153ab7fe28a6', '3372c7c2-039f-4308-aafa-44d379d82bf5', 'AUD-SPK-12-012', NULL, 'AUD-SPK-12-012', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('e49c4692-8336-485d-9009-a4c9d4388c77', '49f0aed3-5425-4b60-bf73-44f5b894320e', 'AUD-SPK-CP12-001', NULL, 'AUD-SPK-CP12-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('a48a6209-f090-42c4-b9be-b6dd76ce4755', '49f0aed3-5425-4b60-bf73-44f5b894320e', 'AUD-SPK-CP12-002', NULL, 'AUD-SPK-CP12-002', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('8b8beb93-e134-416e-97b0-545ade86b391', '49f0aed3-5425-4b60-bf73-44f5b894320e', 'AUD-SPK-CP12-003', NULL, 'AUD-SPK-CP12-003', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('8894e669-e79b-44fb-92e0-901eff784f31', '49f0aed3-5425-4b60-bf73-44f5b894320e', 'AUD-SPK-CP12-004', NULL, 'AUD-SPK-CP12-004', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('4b99512b-db5f-470f-b031-f07a3dc26d75', '49f0aed3-5425-4b60-bf73-44f5b894320e', 'AUD-SPK-CP12-005', NULL, 'AUD-SPK-CP12-005', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('19e49fcf-80af-48fd-a462-19000e3f8b4e', '9059a946-4dc8-451b-868e-274ece88fe81', 'AUD-SPK-K12.2-001', NULL, 'AUD-SPK-K12.2-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('0924a309-e2b4-497c-bf6d-7a72cb85f34c', '9059a946-4dc8-451b-868e-274ece88fe81', 'AUD-SPK-K12.2-002', NULL, 'AUD-SPK-K12.2-002', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('1756bc35-a2a0-4d5f-813a-6e8a311f4b29', '9059a946-4dc8-451b-868e-274ece88fe81', 'AUD-SPK-K12.2-003', NULL, 'AUD-SPK-K12.2-003', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('7a1a4742-c365-4eb0-896c-83e8347cd0d8', '9059a946-4dc8-451b-868e-274ece88fe81', 'AUD-SPK-K12.2-004', NULL, 'AUD-SPK-K12.2-004', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('f42648a3-d79a-4f1d-850d-a4ec8dc23701', '235d6ed4-6559-467c-8f41-809a64c0101f', 'AUD-SPK-KS118-001', NULL, 'AUD-SPK-KS118-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('76f685bc-0549-473b-8069-79e41e23cc48', '235d6ed4-6559-467c-8f41-809a64c0101f', 'AUD-SPK-KS118-002', NULL, 'AUD-SPK-KS118-002', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('5a440523-17ef-4fd6-9180-2b76c7d553de', '235d6ed4-6559-467c-8f41-809a64c0101f', 'AUD-SPK-KS118-003', NULL, 'AUD-SPK-KS118-003', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('f246b15f-1e76-42d2-af1e-a6a8a19986e2', '235d6ed4-6559-467c-8f41-809a64c0101f', 'AUD-SPK-KS118-004', NULL, 'AUD-SPK-KS118-004', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('efe09fd4-2d50-4fdc-a00e-513abd33be3f', '235d6ed4-6559-467c-8f41-809a64c0101f', 'AUD-SPK-KS118-005', NULL, 'AUD-SPK-KS118-005', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('a585a7b8-7895-4bbf-ab4d-5f618ce9253b', '235d6ed4-6559-467c-8f41-809a64c0101f', 'AUD-SPK-KS118-006', NULL, 'AUD-SPK-KS118-006', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('e20db9b4-04b5-4e3c-ac5c-c54c0f8b4ccf', '235d6ed4-6559-467c-8f41-809a64c0101f', 'AUD-SPK-KS118-007', NULL, 'AUD-SPK-KS118-007', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('1a106f98-a079-435a-b117-cf81b9ee551c', '235d6ed4-6559-467c-8f41-809a64c0101f', 'AUD-SPK-KS118-008', NULL, 'AUD-SPK-KS118-008', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('ed450195-47c1-4519-b41e-76a208dbe90b', 'd44e9148-bac1-4f64-9517-4252f4774aed', 'AUD-STN-GFWID-001', NULL, 'AUD-STN-GFWID-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('d3be8e79-e936-4631-831e-5c07e02b06a3', '86a37dab-48f4-4169-8c00-873a71c77f41', 'AUD-STN-SPS502-001', NULL, 'AUD-STN-SPS502-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('3d9ca6bb-73a1-472c-b0a5-a1ee086621bf', 'ab35ab1c-a7e8-4dc8-97a6-2fc18aa7d08e', 'AV-PROJ-4K-001', NULL, 'AV-PROJ-4K-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('bbd2d707-10cf-4280-8881-0daf5bc042e6', 'ab35ab1c-a7e8-4dc8-97a6-2fc18aa7d08e', 'AV-PROJ-4K-002', NULL, 'AV-PROJ-4K-002', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('b0634b14-a865-49e6-a46a-6d06a63f7efd', 'ab35ab1c-a7e8-4dc8-97a6-2fc18aa7d08e', 'AV-PROJ-4K-003', NULL, 'AV-PROJ-4K-003', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('6cf1d65d-b758-4dbd-b363-7f43308e4366', 'ab35ab1c-a7e8-4dc8-97a6-2fc18aa7d08e', 'AV-PROJ-4K-004', NULL, 'AV-PROJ-4K-004', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('0571e35c-99e0-4430-ab6e-5c70978b8ad2', 'ab35ab1c-a7e8-4dc8-97a6-2fc18aa7d08e', 'AV-PROJ-4K-005', NULL, 'AV-PROJ-4K-005', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('3f8eaa0b-76f5-436e-8ee6-2b6151b23ba1', 'ab35ab1c-a7e8-4dc8-97a6-2fc18aa7d08e', 'AV-PROJ-4K-006', NULL, 'AV-PROJ-4K-006', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('a23d6e34-681b-4ebe-9f20-61c54bc18fdf', '82233cf3-4131-4fe7-a7b6-99d6aeb9366f', 'AV-SCRN-120-001', NULL, 'AV-SCRN-120-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('f74becd2-fb8d-435b-931e-b12364d7dd9c', '82233cf3-4131-4fe7-a7b6-99d6aeb9366f', 'AV-SCRN-120-002', NULL, 'AV-SCRN-120-002', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('1995abf6-03f1-4f8d-ae81-ce093996a94c', '82233cf3-4131-4fe7-a7b6-99d6aeb9366f', 'AV-SCRN-120-003', NULL, 'AV-SCRN-120-003', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('df6e2bbb-6899-453b-9422-de2763e2f86e', '82233cf3-4131-4fe7-a7b6-99d6aeb9366f', 'AV-SCRN-120-004', NULL, 'AV-SCRN-120-004', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('9e2ce546-2807-40ff-ae35-294e357fd9be', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-001', NULL, 'LGT-LED-BAR-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('f64fb95b-ec67-41cc-b354-f26cfa6a7895', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-002', NULL, 'LGT-LED-BAR-002', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('e879a2c3-eb6d-4799-887b-9b1c9b48241f', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-003', NULL, 'LGT-LED-BAR-003', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('6a89cd5a-661f-42ab-9a13-c97fc2e3955c', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-004', NULL, 'LGT-LED-BAR-004', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('e9fbfb77-00b4-43cc-bd9b-dd67809e746b', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-005', NULL, 'LGT-LED-BAR-005', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('19c3d846-d31a-4799-a4a0-2caf642f02ce', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-006', NULL, 'LGT-LED-BAR-006', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('a65e973c-8e79-47c9-b26b-3c7b18ea5224', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-007', NULL, 'LGT-LED-BAR-007', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('134740f4-0e0a-41cc-9428-71755f98ae02', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-008', NULL, 'LGT-LED-BAR-008', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('bccc5f57-190b-46dc-a3d6-03fc00050511', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-009', NULL, 'LGT-LED-BAR-009', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('d2bcd034-93c8-41b3-a674-2df420fb2d13', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-010', NULL, 'LGT-LED-BAR-010', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('89fa71b0-49b2-401a-bbdc-8dd345656642', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-011', NULL, 'LGT-LED-BAR-011', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('48c5de12-03ab-4672-ac27-d3163f544275', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-012', NULL, 'LGT-LED-BAR-012', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('b713acfc-67e2-4a45-878b-4fe2915e762c', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-013', NULL, 'LGT-LED-BAR-013', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('60ef6f63-f227-44bd-a086-7a046634e8ed', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-014', NULL, 'LGT-LED-BAR-014', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('0df57d2d-3986-4194-bda6-957359f13926', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-015', NULL, 'LGT-LED-BAR-015', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('30b440c4-0748-468d-a7eb-b3dedb1759fd', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 'LGT-LED-BAR-016', NULL, 'LGT-LED-BAR-016', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('d4e808f7-082d-4628-9bc4-09ea928f4885', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-001', NULL, 'PWR-DIST-20-001', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('54dced3d-2a0a-475c-8e17-1fbd72c54feb', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-002', NULL, 'PWR-DIST-20-002', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('7da9bd94-cd43-4db9-b570-97ec0ee630f8', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-003', NULL, 'PWR-DIST-20-003', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('370915f5-8dfc-4cc2-b225-a605a4e70ec6', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-004', NULL, 'PWR-DIST-20-004', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('3f9db714-8a70-4476-bbdc-8b496ffd1083', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-005', NULL, 'PWR-DIST-20-005', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('22b8334a-f02c-4fc9-ae7b-358bc52c0380', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-006', NULL, 'PWR-DIST-20-006', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('2ddc25d7-653c-4696-b388-0048273ce49d', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-007', NULL, 'PWR-DIST-20-007', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('904436f5-118c-4788-932e-ffa7c95191a3', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-008', NULL, 'PWR-DIST-20-008', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('0339cd36-388a-4b02-88cc-426991bc0b88', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-009', NULL, 'PWR-DIST-20-009', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00'),
	('e64175fa-ee0b-48f3-aa61-ae7d10474993', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 'PWR-DIST-20-010', NULL, 'PWR-DIST-20-010', 'available', NULL, NULL, '2026-12-25 21:16:07.208511+00', '2026-12-25 21:16:07.208511+00');


--
-- Data for Name: packages; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO "public"."packages" ("id", "sku", "name", "description", "fixed_price", "discount_pct", "image_url", "info_url", "active", "created_at") VALUES
	('aa29eec2-e8f4-4199-acca-526ec0c299d2', 'PKG-CONF-START', 'Conference Room Starter', '4K projector, 120" screen, 2 PA speakers, and dual wireless mic kit.', NULL, 12.00, NULL, NULL, true, '2026-12-25 21:16:07.208511+00'),
	('f2bcdf96-e9cd-4d34-a9a8-19ecc162f812', 'PKG-KEYNOTE', 'Keynote Stage Bundle', 'Flat-rate stage package with projection, sound, power, and accent lighting.', 475.00, 0.00, NULL, NULL, true, '2026-12-25 21:16:07.208511+00'),
	('4b130bc2-1f6f-49ed-96ab-cdf55fb676c2', 'PKG-LGT-AMB', 'Ambient Lighting Kit', 'Set of 4 battery-powered wireless LED uplight bars with power distro.', NULL, 15.00, NULL, NULL, true, '2026-12-25 21:16:07.208511+00'),
	('2c0afcca-2255-4fa3-9e0e-e24be3db8358', 'PKG-AUD-100', 'Audio System for 100 People', 'DJ Audio System for 50~100 People', NULL, 10.00, NULL, NULL, true, '2026-12-25 21:19:02.186544+00');


--
-- Data for Name: package_items; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO "public"."package_items" ("package_id", "inventory_item_id", "qty") VALUES
	('aa29eec2-e8f4-4199-acca-526ec0c299d2', 'ab35ab1c-a7e8-4dc8-97a6-2fc18aa7d08e', 1),
	('aa29eec2-e8f4-4199-acca-526ec0c299d2', '82233cf3-4131-4fe7-a7b6-99d6aeb9366f', 1),
	('aa29eec2-e8f4-4199-acca-526ec0c299d2', '3372c7c2-039f-4308-aafa-44d379d82bf5', 2),
	('aa29eec2-e8f4-4199-acca-526ec0c299d2', '9b8b5e35-994b-4a89-bc41-e991534e419b', 1),
	('f2bcdf96-e9cd-4d34-a9a8-19ecc162f812', 'ab35ab1c-a7e8-4dc8-97a6-2fc18aa7d08e', 1),
	('f2bcdf96-e9cd-4d34-a9a8-19ecc162f812', '82233cf3-4131-4fe7-a7b6-99d6aeb9366f', 1),
	('f2bcdf96-e9cd-4d34-a9a8-19ecc162f812', '3372c7c2-039f-4308-aafa-44d379d82bf5', 2),
	('f2bcdf96-e9cd-4d34-a9a8-19ecc162f812', '9b8b5e35-994b-4a89-bc41-e991534e419b', 2),
	('f2bcdf96-e9cd-4d34-a9a8-19ecc162f812', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 1),
	('f2bcdf96-e9cd-4d34-a9a8-19ecc162f812', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 4),
	('4b130bc2-1f6f-49ed-96ab-cdf55fb676c2', 'b88cac20-cda2-4a95-baf1-df674e2bd858', 4),
	('4b130bc2-1f6f-49ed-96ab-cdf55fb676c2', '5fa4d3a7-6942-46f4-bb8a-f9569fb5c280', 1),
	('2c0afcca-2255-4fa3-9e0e-e24be3db8358', '235d6ed4-6559-467c-8f41-809a64c0101f', 1),
	('2c0afcca-2255-4fa3-9e0e-e24be3db8358', '49f0aed3-5425-4b60-bf73-44f5b894320e', 2),
	('2c0afcca-2255-4fa3-9e0e-e24be3db8358', '86a37dab-48f4-4169-8c00-873a71c77f41', 1);


--
-- Data for Name: pricing_tiers; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO "public"."pricing_tiers" ("id", "name", "discount_pct", "description", "created_at") VALUES
	('48e656be-d895-45c7-8237-0e9174801123', 'Standard', 0.00, 'Default retail pricing for standard bookings.', '2026-12-25 21:16:07.208511+00'),
	('53d8f724-9f41-4cb7-9018-0396fd07d0e5', 'Partner', 10.00, 'Preferred rate for repeat commercial partners.', '2026-12-25 21:16:07.208511+00'),
	('40fe55ea-3719-4c7e-b555-6ec300400eba', 'Enterprise', 20.00, 'Volume agreement pricing for enterprise accounts.', '2026-12-25 21:16:07.208511+00');


--
-- PostgreSQL database dump complete
--

-- \unrestrict hKapxKaMH7w8QUltC6WC5uwqGYxrc9PM87u4LdgQKgK6fjXz7EAL9OlVoarqf0W

RESET ALL;
