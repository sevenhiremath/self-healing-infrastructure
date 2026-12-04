import unittest

from app import app


class Routes(unittest.TestCase):
    def setUp(self):
        self.client = app.test_client()

    def test_home(self):
        response = self.client.get("/")
        self.assertEqual(response.status_code, 200)
        self.assertIn(b"Hello", response.data)

    def test_health(self):
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data, b"OK")

    def test_counter_advances(self):
        first = self.client.get("/counter")
        second = self.client.get("/counter")
        self.assertEqual((first.status_code, second.status_code), (200, 200))
        self.assertEqual(int(second.data), int(first.data) + 1)

    def test_unknown_route(self):
        self.assertEqual(self.client.get("/missing").status_code, 404)
