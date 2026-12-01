import json
from decimal import Decimal
from datetime import datetime
from django.test import TestCase
from unittest.mock import Mock, patch
from django.db import ProgrammingError

import pandas as pd
from sklearn.tree import DecisionTreeClassifier

from datastructures.game.game_model import GameModel
from datastructures.game.ml_agent import FEATURES, MLAgent
from datastructures.graph.digraph import DiGraph
from datastructures.graph.graph import Graph
from datastructures.heap.max_heap import MaxHeap
from datastructures.heap.min_heap import MinHeap
from logistics.services import game_service, graph_service
from logistics.services import dashboard_service
from logistics.services import cargo_services_service
from logistics.services import sql_result_service
from logistics.services import payments_service
from logistics.services import user_contacts_service
from logistics.services import customers_service
from logistics.services import drivers_service
from logistics.services import car_owners_service
from logistics.services import staff_service
from logistics.services import cars_service
from logistics.services import zones_service
from logistics.services import nodes_service
from logistics.services import routes_service
from logistics.services import audit_log_service
from datastructures.graph.graph_algorithms import GraphAlgorithms
from datastructures.graph.wgraph import WGraph
from datastructures.graph.graph_adj_matrix import GraphAdjMatrix


class GraphRepresentationTests(TestCase):
    def test_graph_exposes_independent_adjacency_list_and_matrix_copies(self):
        graph = Graph(["A", "B", "C"])
        graph.insert_edge("A", "B")

        adjacency_list = graph.adjacency_list
        adjacency_matrix = graph.adjacency_matrix
        adjacency_list[0].clear()
        adjacency_matrix[0][1] = 0

        self.assertEqual(graph.adjacency_list, [["B"], ["A"], []])
        self.assertEqual(graph.adjacency_matrix, [
            [0, 1, 0],
            [1, 0, 0],
            [0, 0, 0],
        ])

    def test_set_vertex_preserves_edges_and_rejects_duplicate_values(self):
        graph = Graph(["A", "B"])
        graph.insert_edge("A", "B")

        graph.set_vertex("A", "X")

        self.assertEqual(graph.vertices, ["X", "B"])
        self.assertEqual(graph.adjacent_of_vertex("X"), ["B"])
        with self.assertRaises(ValueError):
            graph.set_vertex("X", "B")

    def test_digraph_keeps_direction_in_both_representations(self):
        graph = DiGraph(["A", "B", "C"])
        graph.insert_edge("A", "B")
        graph.insert_edge("A", "C")

        self.assertEqual(graph.adjacency_list, [["B", "C"], [], []])
        self.assertEqual(graph.adjacency_matrix, [
            [0, 1, 1],
            [0, 0, 0],
            [0, 0, 0],
        ])
        self.assertEqual(graph.size(), 2)
        self.assertFalse(graph.has_cycle())

        graph.insert_edge("B", "A")
        self.assertTrue(graph.has_cycle())

    def test_adjacency_list_setter_replaces_edges(self):
        graph = DiGraph(["A", "B", "C"])
        graph.adjacency_list = [["B", "C"], [], ["A"]]

        self.assertEqual(graph.adjacency_list, [["B", "C"], [], ["A"]])
        self.assertEqual(graph.adjacency_matrix, [
            [0, 1, 1],
            [0, 0, 0],
            [1, 0, 0],
        ])
        with self.assertRaises(ValueError):
            graph.adjacency_list = [["Z"], [], []]

        undirected = Graph(["A", "B"])
        with self.assertRaises(ValueError):
            undirected.adjacency_list = [["B"], []]  # not symmetric


class GraphRepresentationViewTests(TestCase):
    @patch("logistics.views.views.graph_service.get_graph_representation")
    def test_graph_page_renders_database_representations(self, get_graph_data):
        city_a = {"id": 1, "city_name": "City A", "state": "State"}
        city_b = {"id": 2, "city_name": "City B", "state": "State"}
        get_graph_data.return_value = {
            "nodes": [city_a, city_b],
            "edges": [{"origin": 1, "destination": 2}],
            "adjacency_list": [
                {"vertex": city_a, "neighbors": [city_b]},
                {"vertex": city_b, "neighbors": []},
            ],
            "matrix_rows": [
                {"vertex": city_a, "values": [0, 1]},
                {"vertex": city_b, "values": [0, 0]},
            ],
            "vertex_count": 2,
            "edge_count": 1,
        }

        response = self.client.get("/graphs/")

        self.assertEqual(response.status_code, 200)
        self.assertContains(response, "Adjacency list")
        self.assertContains(response, "Adjacency matrix")
        self.assertContains(response, "City A")
        self.assertContains(response, "City B")


class GraphServiceRepresentationTests(TestCase):
    def test_graph_representation_uses_listed_nodes_and_directed_routes(self):
        nodes = [
            {"id": 1, "city_name": "City A", "state": "State"},
            {"id": 2, "city_name": "City B", "state": "State"},
        ]
        routes = [{"origin_node_id": 1, "destination_node_id": 2}]
        node_query = Mock()
        node_query.order_by.return_value.values.return_value = nodes
        route_query = Mock()
        route_query.order_by.return_value.values.return_value = routes

        with (
            patch(
                "logistics.services.graph_service.Node.objects.filter",
                return_value=node_query,
            ),
            patch(
                "logistics.services.graph_service.Route.objects.filter",
                return_value=route_query,
            ),
        ):
            result = graph_service.get_graph_representation()

        self.assertEqual(result["vertex_count"], 2)
        self.assertEqual(result["edge_count"], 1)
        self.assertEqual(
            [row["values"] for row in result["matrix_rows"]],
            [[0, 1], [0, 0]],
        )
        self.assertEqual(
            result["adjacency_list"][0]["neighbors"],
            [nodes[1]],
        )


class GraphAlgorithmsTests(TestCase):
    def setUp(self):
        self.algo = GraphAlgorithms()
        # Undirected: A-B 1, B-C 2, A-C 4, C-D 1
        self.undirected = WGraph(["A", "B", "C", "D"])
        self.undirected.insert_edge("A", "B", 1)
        self.undirected.insert_edge("B", "C", 2)
        self.undirected.insert_edge("A", "C", 4)
        self.undirected.insert_edge("C", "D", 1)

    def test_bfs_and_dfs_order(self):
        graph = Graph(["A", "B", "C", "D"])
        graph.insert_edge("A", "B")
        graph.insert_edge("A", "C")
        graph.insert_edge("B", "D")

        self.assertEqual(self.algo.breadth_first_search(graph, "A"), ["A", "B", "C", "D"])
        self.assertEqual(self.algo.depth_first_search(graph, "A"), ["A", "B", "D", "C"])

    def test_dijkstra_shortest_distances(self):
        distance = self.algo.dijkstra(self.undirected, "A")

        self.assertEqual(distance, {"A": 0.0, "B": 1, "C": 3, "D": 4})

    def test_bellman_ford_matches_dijkstra_on_undirected_graph(self):
        distance = self.algo.bellman_ford(self.undirected, "A")

        self.assertEqual(distance, {"A": 0.0, "B": 1, "C": 3, "D": 4})

    def test_bellman_ford_handles_negative_edges_in_directed_graph(self):
        graph = WGraph(["A", "B", "C", "D"], directed=True)
        graph.insert_edge("A", "B", 4)
        graph.insert_edge("A", "C", 2)
        graph.insert_edge("C", "B", -1)
        graph.insert_edge("B", "D", 1)

        distance = self.algo.bellman_ford(graph, "A")

        self.assertEqual(distance, {"A": 0.0, "B": 1, "C": 2, "D": 2})

    def test_bellman_ford_detects_negative_cycle(self):
        graph = WGraph(["A", "B", "C"], directed=True)
        graph.insert_edge("A", "B", 1)
        graph.insert_edge("B", "C", -2)
        graph.insert_edge("C", "A", -1)

        with self.assertRaises(RuntimeError):
            self.algo.bellman_ford(graph, "A")

    def test_prim_builds_minimum_spanning_tree(self):
        mst = self.algo.prim(self.undirected, "A")

        self.assertEqual(len(mst), 3)
        self.assertEqual(sum(edge.w for edge in mst), 4)

    def test_kruskal_builds_minimum_spanning_tree(self):
        mst = self.algo.kruskal(self.undirected)

        self.assertEqual(len(mst), 3)
        self.assertEqual(sum(edge.w for edge in mst), 4)


class GraphAdjMatrixTests(TestCase):
    def test_matrix_and_list_reflect_inserted_edges(self):
        graph = GraphAdjMatrix(["A", "B", "C"])
        graph.insert_edge("A", "B")

        self.assertEqual(graph.adjacency_matrix, [
            [0, 1, 0],
            [1, 0, 0],
            [0, 0, 0],
        ])
        self.assertEqual(graph.adjacency_list, [["B"], ["A"], []])
        self.assertEqual(graph.order(), 3)
        self.assertEqual(graph.size(), 1)

    def test_matrix_getter_returns_independent_copy(self):
        graph = GraphAdjMatrix(["A", "B"])
        graph.insert_edge("A", "B")

        matrix = graph.adjacency_matrix
        matrix[0][1] = 0

        self.assertEqual(graph.adjacency_matrix, [[0, 1], [1, 0]])

    def test_matrix_setter_validates_input(self):
        graph = GraphAdjMatrix(["A", "B"])

        graph.adjacency_matrix = [[0, 1], [1, 0]]
        self.assertEqual(graph.size(), 1)

        with self.assertRaises(ValueError):
            graph.adjacency_matrix = [[0, 1], [0, 0]]  # not symmetric
        with self.assertRaises(ValueError):
            graph.adjacency_matrix = [[0, 2], [2, 0]]  # values not 0/1
        with self.assertRaises(ValueError):
            graph.adjacency_matrix = [[0, 1, 0], [1, 0, 0]]  # wrong shape

    def test_adjacency_list_setter_replaces_edges(self):
        graph = GraphAdjMatrix(["A", "B", "C"], directed=True)
        graph.adjacency_list = [["B", "C"], [], ["A"]]

        self.assertEqual(graph.adjacency_list, [["B", "C"], [], ["A"]])
        self.assertEqual(graph.adjacency_matrix, [
            [0, 1, 1],
            [0, 0, 0],
            [1, 0, 0],
        ])
        with self.assertRaises(ValueError):
            graph.adjacency_list = [["Z"], [], []]  # unknown vertex
        with self.assertRaises(ValueError):
            graph.adjacency_list = [["B", "B"], [], []]  # duplicate neighbor

        undirected = GraphAdjMatrix(["A", "B"])
        with self.assertRaises(ValueError):
            undirected.adjacency_list = [["B"], []]  # not symmetric

    def test_delete_vertex_removes_row_and_column(self):
        graph = GraphAdjMatrix(["A", "B", "C"])
        graph.insert_edge("A", "B")
        graph.insert_edge("B", "C")

        graph.delete_vertex("B")

        self.assertEqual(graph.vertices, ["A", "C"])
        self.assertEqual(graph.adjacency_matrix, [[0, 0], [0, 0]])

    def test_traversals_cycles_and_islands(self):
        graph = GraphAdjMatrix(["A", "B", "C", "D"])
        graph.insert_edge("A", "B")
        graph.insert_edge("A", "C")
        graph.insert_edge("B", "D")

        self.assertEqual(graph.bfs("A"), ["A", "B", "C", "D"])
        self.assertEqual(graph.dfs_rec("A"), ["A", "B", "D", "C"])
        self.assertEqual(graph.dfs_iter("A"), ["A", "B", "D", "C"])
        self.assertFalse(graph.has_cycle())
        self.assertEqual(graph.count_islands(), 1)

        graph.insert_edge("C", "D")
        self.assertTrue(graph.has_cycle())


class MapGraphDataServiceTests(TestCase):
    @patch("logistics.services.graph_service.execute_result_sets")
    def test_map_data_maps_all_three_sql_result_sets(self, execute):
        execute.return_value = [
            [{
                "id": 1,
                "city_name": "A",
                "state": "State A",
                "latitude": -17.0,
                "longitude": -63.0,
                "listed": True,
            }],
            [
                {
                    "origin_node": 1,
                    "destination_node": 2,
                    "range_km": Decimal("12.50"),
                    "time_lapse": "00:30:00",
                    "gas_cost": Decimal("4.00"),
                    "cash_cost": Decimal("2.00"),
                    "total_cost": Decimal("6.00"),
                    "locked_road": False,
                    "google_json": (
                        '{"directions":{"overview_polyline":"encoded"}}'
                    ),
                },
                {
                    "origin_node": 2,
                    "destination_node": 1,
                    "range_km": Decimal("12.50"),
                    "time_lapse": "00:30:00",
                    "gas_cost": Decimal("4.00"),
                    "cash_cost": Decimal("2.00"),
                    "total_cost": Decimal("6.00"),
                    "locked_road": True,
                    "google_json": "[]",
                },
            ],
            [{
                "origin_node": 2,
                "origin_city": "B",
                "destination_node": 1,
                "destination_city": "A",
                "alert_type": "Bloqueo/Restricción",
                "description": None,
                "locked_road": True,
                "last_updated_at": None,
            }],
        ]

        result = graph_service.get_map_data()

        execute.assert_called_once_with("EXEC dbo.sp_map_get_graph_data")
        self.assertEqual(len(result["nodes"]), 1)
        self.assertEqual(result["edges"][0]["origin"], 1)
        self.assertTrue(result["edges"][0]["two_way"])
        self.assertEqual(result["edges"][0]["polyline"], "encoded")
        self.assertIsNone(result["edges"][1]["polyline"])
        self.assertEqual(len(result["alerts"]), 1)

    @patch(
        "logistics.services.graph_service.execute_result_sets",
        return_value=[[], []],
    )
    def test_map_data_rejects_unexpected_result_set_count(self, execute):
        with self.assertRaises(sql_result_service.SqlResultShapeError):
            graph_service.get_map_data()
        execute.assert_called_once_with("EXEC dbo.sp_map_get_graph_data")


class GraphDataApiTests(TestCase):
    @patch("logistics.views.api_views.graph_service.get_map_data")
    def test_graph_endpoint_returns_sql_backed_map_payload(self, get_map_data):
        payload = {"nodes": [], "edges": [], "alerts": []}
        get_map_data.return_value = payload

        response = self.client.get("/api/graph/")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), payload)
        get_map_data.assert_called_once_with()


class RouteMapPageTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="route-map-page-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_route_map_page_exposes_graph_and_calculation_apis(self):
        response = self.client.get("/dashboard/geography/route-map/")

        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'data-graph-url="/api/graph/"')
        self.assertContains(
            response,
            'data-calculate-url="/api/geography/routes/calculate/"',
        )
        self.assertContains(response, "/static/logistics/admin/js/route_map.js")
        self.assertContains(response, 'max="30" step="0.001" value="1.5"')
        self.assertNotContains(response, "const NODES = [")
        self.assertNotContains(response, "const EDGES = [")
        self.assertNotContains(response, "2 Bloqueos")


class GraphDemoApiTests(TestCase):
    def post(self, kind, payload):
        return self.client.post(
            f"/api/graphs/{kind}/", json.dumps(payload),
            content_type="application/json",
        )

    def test_default_graph_has_matrix_and_list(self):
        data = self.client.get("/api/graphs/graph/").json()
        self.assertEqual(data["order"], 5)
        self.assertEqual(data["size"], 5)
        self.assertEqual(data["adjacency_list"][0], ["B", "C"])

    def test_matrix_and_list_setters_through_api(self):
        response = self.post("digraph", {
            "vertices": ["A", "B"], "matrix": [[0, 1], [0, 0]]})
        self.assertEqual(response.json()["adjacency_list"], [["B"], []])

        response = self.post("digraph", {
            "vertices": ["A", "B"], "adjacency_list": [[], ["A"]]})
        self.assertEqual(response.json()["adjacency_matrix"], [[0, 0], [1, 0]])

    def test_setter_errors_return_400(self):
        response = self.post("graph", {
            "vertices": ["A", "B"], "matrix": [[0, 1], [0, 0]]})
        self.assertEqual(response.status_code, 400)  # not symmetric
        self.assertEqual(self.client.get("/api/graphs/nope/").status_code, 404)


class HeapInterfaceTests(TestCase):
    def test_min_and_max_heaps_implement_the_restored_interface(self):
        min_heap = MinHeap()
        max_heap = MaxHeap()
        for value in (3, 1, 2):
            min_heap.insert(value)
            max_heap.insert(value)

        self.assertEqual(min_heap.extract_root(), 1)
        self.assertEqual(max_heap.extract_root(), 3)


class MLAgentExplanationTests(TestCase):
    def setUp(self):
        features = [[0] * 9, [0] * 9, [0] * 9]
        features[1][0] = 1
        features[2][0] = -1
        labels = [4, 5, 6]
        self.tree = DecisionTreeClassifier(random_state=42)
        self.tree.fit(pd.DataFrame(features, columns=FEATURES), labels)
        self.agent = MLAgent.__new__(MLAgent)
        self.agent.tree = self.tree
        self.agent.accuracy = 1.0

    def test_move_explanation_contains_the_actual_decision_path(self):
        model = GameModel()
        model.make_move((0, 0), "X")

        move, explanation = self.agent.get_move_with_explanation(model)

        self.assertEqual(move, (1, 2))
        self.assertEqual(explanation["predicted_cell"], 6)
        self.assertEqual(explanation["selected_cell"], 6)
        self.assertFalse(explanation["fallback_used"])
        self.assertEqual(explanation["accuracy"], 1.0)
        self.assertTrue(explanation["path"])
        self.assertEqual(explanation["path"][0]["cell"], 1)
        self.assertEqual(explanation["path"][0]["value"], 1)
        json.dumps(explanation)

    def test_move_explanation_reports_fallback_for_an_occupied_prediction(self):
        self.tree.fit(
            pd.DataFrame([[0] * 9, [1] + [0] * 8], columns=FEATURES),
            [0, 0],
        )
        model = GameModel()
        model.make_move((0, 0), "X")

        move, explanation = self.agent.get_move_with_explanation(model)

        self.assertEqual(move, (0, 1))
        self.assertEqual(explanation["predicted_cell"], 1)
        self.assertEqual(explanation["selected_cell"], 2)
        self.assertTrue(explanation["fallback_used"])


class GameServiceMLExplanationTests(TestCase):
    def test_ml_explanation_is_included_in_move_response(self):
        explanation = {
            "selected_cell": 2,
            "predicted_cell": 2,
            "fallback_used": False,
            "accuracy": 0.9,
            "path": [],
        }
        initial_game = {
            "id": 12,
            "board": "---------",
            "turn": "X",
            "mode": "ml",
            "status": "playing",
        }
        updated_game = {
            **initial_game,
            "board": "XO-------",
            "turn": "X",
        }
        ml_agent = Mock()
        ml_agent.get_move_with_explanation.return_value = ((0, 1), explanation)

        with (
            patch.object(game_service, "sp_get_game", side_effect=[initial_game, updated_game]),
            patch.object(game_service, "sp_make_move", return_value=game_service.STATUS_OK),
            patch.object(game_service, "_get_ml_agent", return_value=ml_agent),
        ):
            result = game_service.play_move(12, 0, 0)

        self.assertEqual(result["ml_explanation"], explanation)


class DashboardResultSetTests(TestCase):
    def test_result_set_reader_maps_each_result_set_by_column_name(self):
        cursor = Mock()
        cursor.description = [("first_value",)]
        cursor.fetchall.side_effect = [[(1,)], [(2,)]]

        second_result_set = False

        def advance_result_set():
            nonlocal second_result_set
            if second_result_set:
                return False
            second_result_set = True
            cursor.description = [("second_value",)]
            return True

        cursor.nextset.side_effect = advance_result_set

        result_sets = dashboard_service._read_result_sets(cursor)

        self.assertEqual(
            result_sets,
            [[{"first_value": 1}], [{"second_value": 2}]],
        )

    def test_revenue_months_are_passed_as_sql_parameters(self):
        cursor = Mock()
        cursor.__enter__ = Mock(return_value=cursor)
        cursor.__exit__ = Mock(return_value=False)
        cursor.description = [("mes",), ("anio",), ("total_ingresos",)]
        cursor.fetchall.return_value = [(11, 2026, 1250)]
        cursor.nextset.return_value = False

        with patch.object(
            sql_result_service.connection,
            "cursor",
            return_value=cursor,
        ):
            result = dashboard_service.get_revenue_by_month(3)

        cursor.execute.assert_called_once_with(
            "EXEC dbo.sp_dashboard_get_revenue_by_month @months=%s",
            [3],
        )
        self.assertEqual(
            result,
            [{"mes": 11, "anio": 2026, "total_ingresos": 1250}],
        )

    def test_recent_services_rejects_non_positive_limit(self):
        with self.assertRaises(ValueError):
            dashboard_service.get_recent_services(0)


class DashboardApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="dashboard-test",
            password="test-password",
        )
        self.client.force_login(user)

    def test_dashboard_api_requires_authentication(self):
        self.client.logout()

        response = self.client.get("/api/dashboard/kpis/")

        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.json(), {"error": "Authentication required"})

    def test_dashboard_template_exposes_data_endpoints_and_script(self):
        response = self.client.get("/dashboard/")

        self.assertEqual(response.status_code, 200)
        for endpoint in (
            "/api/dashboard/kpis/",
            "/api/dashboard/fleet-availability/",
            "/api/dashboard/pending-balances/",
            "/api/dashboard/revenue-by-month/",
            "/api/dashboard/services-by-type/",
            "/api/dashboard/recent-services/",
            "/api/graph/",
        ):
            self.assertContains(response, endpoint)
        self.assertContains(response, "logistics/admin/js/dashboard.js")

    @patch(
        "logistics.views.dashboard_api_views.dashboard_service."
        "get_fleet_availability"
    )
    def test_fleet_endpoint_returns_tabular_function_result(self, get_fleet):
        get_fleet.return_value = {
            "en_ruta": 4,
            "total": 10,
            "porcentaje": 40,
        }

        response = self.client.get("/api/dashboard/fleet-availability/")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), get_fleet.return_value)

    @patch(
        "logistics.views.dashboard_api_views.dashboard_service."
        "get_recent_services"
    )
    def test_recent_services_endpoint_validates_limit(self, get_recent):
        response = self.client.get("/api/dashboard/recent-services/?top_n=0")

        self.assertEqual(response.status_code, 400)
        get_recent.assert_not_called()


class CargoServicesServiceTests(TestCase):
    @patch(
        "logistics.services.cargo_services_service."
        "execute_single_result_set"
    )
    def test_service_status_list_uses_database_procedure(self, execute):
        execute.return_value = [{"status_id": 1, "status_name": "Pendiente"}]

        result = cargo_services_service.list_service_statuses()

        execute.assert_called_once_with("EXEC dbo.sp_service_status_list")
        self.assertEqual(result, execute.return_value)

    @patch(
        "logistics.services.cargo_services_service."
        "execute_single_row"
    )
    def test_service_status_kpis_uses_single_row_procedure(self, execute):
        execute.return_value = {"total_statuses": 5, "active_statuses": 5}

        result = cargo_services_service.get_service_status_kpis()

        execute.assert_called_once_with(
            "EXEC dbo.sp_service_status_get_kpis"
        )
        self.assertEqual(result, execute.return_value)

    @patch(
        "logistics.services.cargo_services_service.execute_result_sets"
    )
    def test_service_status_flow_maps_two_result_sets(self, execute):
        execute.return_value = [
            [{"status_id": 1, "status_name": "Pendiente"}],
            [{"from_status_id": 1, "to_status_id": 2}],
        ]

        result = cargo_services_service.get_service_status_flow()

        execute.assert_called_once_with(
            "EXEC dbo.sp_service_status_get_flow"
        )
        self.assertEqual(
            result,
            {
                "statuses": execute.return_value[0],
                "transitions": execute.return_value[1],
            },
        )

    @patch(
        "logistics.services.cargo_services_service.execute_result_sets",
        return_value=[[]],
    )
    def test_service_status_flow_rejects_unexpected_result_set_count(
        self,
        execute,
    ):
        with self.assertRaises(sql_result_service.SqlResultShapeError):
            cargo_services_service.get_service_status_flow()

        execute.assert_called_once_with(
            "EXEC dbo.sp_service_status_get_flow"
        )

    @patch("logistics.services.cargo_services_service.execute_single_result_set")
    def test_list_filters_and_pagination_are_sql_parameters(self, execute):
        execute.return_value = [{"service_id": 41, "total_rows": 1}]

        result = cargo_services_service.list_cargo_services(
            customer_id=8,
            status_id=2,
            page_number=2,
            page_size=10,
        )

        self.assertEqual(
            execute.call_args.args[1],
            [None, None, 8, None, 2, 2, 10],
        )
        self.assertEqual(result["total_rows"], 1)
        self.assertEqual(result["results"], execute.return_value)

    @patch("logistics.services.cargo_services_service.execute_single_row")
    def test_status_count_function_receives_period_parameters(self, execute):
        execute.return_value = {"service_count": 4}

        result = cargo_services_service.get_services_count_by_status(
            status_id=3,
            month=11,
            year=2026,
        )

        self.assertEqual(execute.call_args.args[1], [3, 11, 2026])
        self.assertEqual(result, {"service_count": 4})

    def test_status_count_requires_month_and_year_together(self):
        with self.assertRaises(ValueError):
            cargo_services_service.get_services_count_by_status(3, month=11)


class CargoServicesApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="cargo-services-test",
            password="test-password",
        )
        self.client.force_login(user)

    def test_service_status_catalog_template_exposes_real_api_urls(self):
        response = self.client.get("/dashboard/catalogs/service-statuses/")

        self.assertEqual(response.status_code, 200)
        for endpoint in (
            "/api/catalogs/service-statuses/",
            "/api/catalogs/service-statuses/kpis/",
            "/api/catalogs/service-statuses/flow/",
        ):
            self.assertContains(response, endpoint)
        self.assertContains(
            response,
            "logistics/admin/js/service_statuses.js",
        )
        self.assertNotContains(response, "Nuevo Estado")
        self.assertNotContains(response, "EST-SOL")

    def test_cargo_services_template_exposes_api_urls_and_csrf_token(self):
        response = self.client.get("/dashboard/operations/cargo-services/")

        self.assertEqual(response.status_code, 200)
        for endpoint in (
            "/api/operations/cargo-services/",
            "/api/operations/cargo-services/kpis/",
            "/api/operations/cargo-services/customers/",
            "/api/operations/cargo-services/zones/",
            "/api/operations/cargo-services/statuses/",
            "/api/operations/cargo-services/drivers/available/",
            "/api/operations/cargo-services/suggest-price/",
            "/api/dashboard/services-by-type/",
            "/api/graph/",
        ):
            self.assertContains(response, endpoint)
        self.assertContains(response, "logistics/admin/js/cargo_services.js")
        self.assertContains(response, 'name="csrfmiddlewaretoken"')

    @patch(
        "logistics.views.cargo_services_api_views."
        "cargo_services_service.list_service_statuses"
    )
    def test_catalog_status_list_reuses_operations_status_service(
        self,
        list_statuses,
    ):
        list_statuses.return_value = [
            {"status_id": 1, "status_name": "Pendiente"}
        ]

        response = self.client.get("/api/catalogs/service-statuses/")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), list_statuses.return_value)
        list_statuses.assert_called_once_with()

    @patch(
        "logistics.views.cargo_services_api_views."
        "cargo_services_service.get_service_status_kpis"
    )
    def test_catalog_status_kpis_endpoint_returns_procedure_data(
        self,
        get_kpis,
    ):
        get_kpis.return_value = {"total_statuses": 5, "active_statuses": 5}

        response = self.client.get(
            "/api/catalogs/service-statuses/kpis/"
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), get_kpis.return_value)
        get_kpis.assert_called_once_with()

    @patch(
        "logistics.views.cargo_services_api_views."
        "cargo_services_service.get_service_status_flow"
    )
    def test_catalog_status_flow_endpoint_returns_statuses_and_transitions(
        self,
        get_flow,
    ):
        get_flow.return_value = {
            "statuses": [{"status_id": 1}],
            "transitions": [{"from_status_id": 1, "to_status_id": 2}],
        }

        response = self.client.get(
            "/api/catalogs/service-statuses/flow/"
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), get_flow.return_value)
        get_flow.assert_called_once_with()

    @patch(
        "logistics.views.cargo_services_api_views."
        "cargo_services_service.create_cargo_service"
    )
    def test_create_requires_all_database_fields(self, create_service):
        response = self.client.post(
            "/api/operations/cargo-services/",
            data=json.dumps({"customer_id": 1}),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 400)
        create_service.assert_not_called()

    @patch(
        "logistics.views.cargo_services_api_views."
        "cargo_services_service.create_cargo_service"
    )
    def test_create_returns_created_service_payload(self, create_service):
        create_service.return_value = {"service_id": 12, "status_id": 1}
        payload = {
            "customer_id": 3,
            "zone_id": 2,
            "cargo_type_id": 1,
            "cargo_detail": "Furniture move",
            "origin": "Origin address",
            "destination": "Destination address",
            "date_time_scheduled": "2026-12-01T10:00:00+02:00",
            "agreed_price": 350,
        }

        response = self.client.post(
            "/api/operations/cargo-services/",
            data=json.dumps(payload),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json(), create_service.return_value)
        self.assertEqual(
            create_service.call_args.kwargs["agreed_price"],
            Decimal("350"),
        )
        self.assertEqual(
            create_service.call_args.kwargs["date_time_scheduled"],
            datetime(2026, 12, 1, 8),
        )
        self.assertIsNone(create_service.call_args.kwargs["driver_id"])

    @patch(
        "logistics.views.cargo_services_api_views."
        "cargo_services_service.assign_cargo_service_driver"
    )
    def test_driver_assignment_is_an_update_not_resource_creation(
        self,
        assign_driver,
    ):
        assign_driver.return_value = {
            "service_id": 41,
            "driver_id": 7,
            "status_id": 2,
        }

        response = self.client.post(
            "/api/operations/cargo-services/41/assign-driver/",
            data=json.dumps({"driver_id": 7}),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 200)
        assign_driver.assert_called_once_with(41, 7)

    @patch(
        "logistics.views.cargo_services_api_views."
        "cargo_services_service.get_cargo_service",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se encontró el servicio solicitado. "
            "(51003) (SQLExecDirectW)",
        ),
    )
    def test_sql_not_found_error_becomes_http_404(self, get_service):
        response = self.client.get(
            "/api/operations/cargo-services/999999/"
        )

        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.json()["code"], 51003)
        get_service.assert_called_once_with(999999)

    @patch(
        "logistics.views.cargo_services_api_views."
        "cargo_services_service.list_cargo_services"
    )
    def test_invalid_page_is_rejected_before_service_call(self, list_services):
        response = self.client.get(
            "/api/operations/cargo-services/?page=0"
        )

        self.assertEqual(response.status_code, 400)
        list_services.assert_not_called()


class PaymentsServiceTests(TestCase):
    @patch("logistics.services.payments_service.execute_single_result_set")
    def test_payment_method_list_uses_existing_procedure(self, execute):
        execute.return_value = [
            {"payment_method_id": 1, "method_name": "Efectivo"}
        ]

        result = payments_service.list_payment_methods()

        execute.assert_called_once_with("EXEC dbo.sp_payment_method_list")
        self.assertEqual(result, execute.return_value)

    @patch("logistics.services.payments_service.execute_single_row")
    def test_payment_method_create_binds_trimmed_name(self, execute):
        execute.return_value = {"payment_method_id": 6, "method_name": "Otro"}

        result = payments_service.create_payment_method("  Otro  ")

        execute.assert_called_once_with(
            "EXEC dbo.sp_payment_method_create @method_name=%s",
            ["Otro"],
        )
        self.assertEqual(result, execute.return_value)

    @patch("logistics.services.payments_service.execute_single_row")
    def test_payment_method_update_binds_id_and_trimmed_name(self, execute):
        execute.return_value = {"payment_method_id": 2, "method_name": "QR nuevo"}

        result = payments_service.update_payment_method(2, " QR nuevo ")

        execute.assert_called_once_with(
            "EXEC dbo.sp_payment_method_update "
            "@payment_method_id=%s, @method_name=%s",
            [2, "QR nuevo"],
        )
        self.assertEqual(result, execute.return_value)

    @patch("logistics.services.payments_service.execute_single_row")
    def test_payment_method_detail_and_kpis_use_single_row_procedures(
        self,
        execute,
    ):
        execute.return_value = {"payment_method_id": 1}

        detail = payments_service.get_payment_method(1)
        execute.assert_called_once_with(
            "EXEC dbo.sp_payment_method_get_by_id @payment_method_id=%s",
            [1],
        )

        execute.reset_mock()
        kpis = payments_service.get_payment_method_kpis()
        execute.assert_called_once_with(
            "EXEC dbo.sp_payment_method_get_kpis"
        )

        self.assertEqual(detail, {"payment_method_id": 1})
        self.assertEqual(kpis, {"payment_method_id": 1})

    def test_payment_method_write_validates_name_and_identifier(self):
        with self.assertRaises(ValueError):
            payments_service.create_payment_method(" ")
        with self.assertRaises(ValueError):
            payments_service.create_payment_method("x" * 51)
        with self.assertRaises(ValueError):
            payments_service.update_payment_method(True, "Valid")

    @patch("logistics.services.payments_service.execute_single_result_set")
    def test_receipt_filters_are_bound_as_sql_parameters(self, execute):
        execute.return_value = [{"receipt_number": 12}]
        date_from = datetime(2026, 11, 1).date()
        date_to = datetime(2026, 11, 30).date()

        result = payments_service.list_payment_receipts(
            cargo_service_id=1022,
            payment_method=2,
            date_from=date_from,
            date_to=date_to,
        )

        self.assertEqual(
            execute.call_args.args[1],
            [1022, None, 2, date_from, date_to],
        )
        self.assertEqual(result, execute.return_value)

    @patch("logistics.services.payments_service.execute_single_row")
    def test_create_payment_is_parameterized_and_returns_receipt_number(
        self,
        execute,
    ):
        execute.return_value = {
            "receipt_number": 81,
            "remaining_balance": Decimal("12.50"),
        }

        result = payments_service.create_payment_receipt(
            cargo_service_id=1022,
            payment_method=2,
            amount="12.50",
            voucher_details="Bank transfer",
        )

        self.assertEqual(
            execute.call_args.args[1],
            [1022, 2, Decimal("12.50"), None, "Bank transfer"],
        )
        self.assertEqual(result["receipt_number"], 81)

    def test_create_payment_rejects_amount_outside_sql_decimal_shape(self):
        with self.assertRaises(ValueError):
            payments_service.create_payment_receipt(
                cargo_service_id=1022,
                payment_method=2,
                amount="1.001",
            )


class PaymentsApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="payments-test",
            password="test-password",
        )
        self.client.force_login(user)

    def test_payment_method_catalog_template_exposes_real_api_urls(self):
        response = self.client.get("/dashboard/catalogs/payment-methods/")

        self.assertEqual(response.status_code, 200)
        for endpoint in (
            "/api/catalogs/payment-methods/",
            "/api/catalogs/payment-methods/kpis/",
        ):
            self.assertContains(response, endpoint)
        self.assertContains(
            response,
            "logistics/admin/js/payment_methods.js",
        )
        self.assertContains(response, 'name="csrfmiddlewaretoken"')
        self.assertNotContains(response, "QR Simple Interbancario")
        self.assertNotContains(response, "Titular de la Cuenta")

    def test_payments_template_exposes_api_urls_and_csrf_token(self):
        response = self.client.get("/dashboard/operations/payments/")

        self.assertEqual(response.status_code, 200)
        for endpoint in (
            "/api/operations/payments/",
            "/api/operations/payments/kpis-by-method/",
            "/api/operations/payments/revenue-variation/",
            "/api/operations/payments/services-with-balance/",
            "/api/operations/payments/methods/",
            "/api/dashboard/pending-balances/",
            "/api/operations/cargo-services/customers/",
        ):
            self.assertContains(response, endpoint)
        self.assertContains(response, "logistics/admin/js/payments.js")
        self.assertContains(response, 'name="csrfmiddlewaretoken"')

    @patch(
        "logistics.views.payments_api_views."
        "payments_service.list_payment_methods"
    )
    @patch(
        "logistics.views.payments_api_views."
        "payments_service.create_payment_method"
    )
    def test_payment_method_catalog_lists_and_creates(
        self,
        create_method,
        list_methods,
    ):
        list_methods.return_value = [
            {"payment_method_id": 1, "method_name": "Efectivo"}
        ]
        create_method.return_value = {
            "payment_method_id": 6,
            "method_name": "Otro",
        }

        list_response = self.client.get("/api/catalogs/payment-methods/")
        create_response = self.client.post(
            "/api/catalogs/payment-methods/",
            data=json.dumps({"method_name": "Otro"}),
            content_type="application/json",
        )

        self.assertEqual(list_response.status_code, 200)
        self.assertEqual(list_response.json(), list_methods.return_value)
        self.assertEqual(create_response.status_code, 201)
        self.assertEqual(create_response.json(), create_method.return_value)
        create_method.assert_called_once_with("Otro")

    @patch(
        "logistics.views.payments_api_views."
        "payments_service.get_payment_method"
    )
    @patch(
        "logistics.views.payments_api_views."
        "payments_service.update_payment_method"
    )
    def test_payment_method_detail_reads_and_updates(
        self,
        update_method,
        get_method,
    ):
        get_method.return_value = {
            "payment_method_id": 2,
            "method_name": "QR",
        }
        update_method.return_value = {
            "payment_method_id": 2,
            "method_name": "QR nuevo",
        }

        get_response = self.client.get("/api/catalogs/payment-methods/2/")
        update_response = self.client.put(
            "/api/catalogs/payment-methods/2/",
            data=json.dumps({"method_name": "QR nuevo"}),
            content_type="application/json",
        )

        self.assertEqual(get_response.status_code, 200)
        self.assertEqual(get_response.json(), get_method.return_value)
        self.assertEqual(update_response.status_code, 200)
        self.assertEqual(update_response.json(), update_method.return_value)
        get_method.assert_called_once_with(2)
        update_method.assert_called_once_with(2, "QR nuevo")

    @patch(
        "logistics.views.payments_api_views."
        "payments_service.get_payment_method_kpis"
    )
    def test_payment_method_kpis_endpoint_returns_sql_data(self, get_kpis):
        get_kpis.return_value = {"active_methods": 5}

        response = self.client.get("/api/catalogs/payment-methods/kpis/")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), get_kpis.return_value)
        get_kpis.assert_called_once_with()

    @patch(
        "logistics.views.payments_api_views."
        "payments_service.create_payment_method",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]Ya existe un método de pago activo con ese nombre. "
            "(54102) (SQLExecDirectW)",
        ),
    )
    def test_duplicate_payment_method_maps_to_http_409(self, create_method):
        response = self.client.post(
            "/api/catalogs/payment-methods/",
            data=json.dumps({"method_name": "Duplicado"}),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["code"], 54102)
        create_method.assert_called_once_with("Duplicado")

    @patch(
        "logistics.views.payments_api_views."
        "payments_service.update_payment_method",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se encontró el método de pago activo. "
            "(54104) (SQLExecDirectW)",
        ),
    )
    def test_missing_payment_method_maps_to_http_404(self, update_method):
        response = self.client.put(
            "/api/catalogs/payment-methods/999/",
            data=json.dumps({"method_name": "Nombre"}),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.json()["code"], 54104)
        update_method.assert_called_once_with(999, "Nombre")

    @patch(
        "logistics.views.payments_api_views."
        "payments_service.create_payment_receipt"
    )
    def test_create_payment_validates_amount_before_sql(self, create_payment):
        response = self.client.post(
            "/api/operations/payments/",
            data=json.dumps({
                "cargo_service_id": 1022,
                "payment_method": 2,
                "amount": "0",
            }),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 400)
        create_payment.assert_not_called()

    @patch(
        "logistics.views.payments_api_views."
        "payments_service.get_payment_receipt",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se encontró el recibo solicitado. "
            "(51030) (SQLExecDirectW)",
        ),
    )
    def test_missing_receipt_maps_to_http_404(self, get_receipt):
        response = self.client.get("/api/operations/payments/2147483647/")

        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.json()["code"], 51030)
        get_receipt.assert_called_once_with(2147483647)

    @patch(
        "logistics.views.payments_api_views."
        "payments_service.list_payment_receipts"
    )
    def test_invalid_date_filter_is_rejected(self, list_receipts):
        response = self.client.get(
            "/api/operations/payments/?date_from=not-a-date"
        )

        self.assertEqual(response.status_code, 400)
        list_receipts.assert_not_called()


class UserContactsServiceTests(TestCase):
    @patch("logistics.services.user_contacts_service.execute_single_result_set")
    def test_mobile_list_calls_stored_procedure_with_user_id(self, execute):
        execute.return_value = [{"mobile": "70000000", "is_primary": True}]

        result = user_contacts_service.get_user_mobiles(12)

        execute.assert_called_once_with(
            "EXEC dbo.sp_user_mobiles_get @user_id=%s",
            [12],
        )
        self.assertEqual(result, execute.return_value)

    @patch("logistics.services.user_contacts_service.execute_single_row")
    def test_address_add_binds_values_and_primary_flag(self, execute):
        execute.return_value = {
            "user_id": 12,
            "address": "Main Street",
            "is_primary": True,
        }

        result = user_contacts_service.add_user_address(
            12,
            "  Main Street  ",
            True,
        )

        execute.assert_called_once_with(
            "EXEC dbo.sp_user_address_add "
            "@user_id=%s, @address=%s, @is_primary=%s",
            [12, "Main Street", True],
        )
        self.assertEqual(result["is_primary"], True)

    def test_contact_and_primary_flag_are_validated(self):
        with self.assertRaises(ValueError):
            user_contacts_service.add_user_mobile(12, " " * 21)
        with self.assertRaises(ValueError):
            user_contacts_service.add_user_address(12, "Address", 1)


class UserContactsApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        self.user_model = get_user_model()
        self.user = self.user_model.objects.create_user(
            username="contacts-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(self.user)

    def test_people_templates_expose_user_contacts_modal_and_urls(self):
        for path in (
            "/dashboard/people/customers/",
            "/dashboard/people/drivers/",
            "/dashboard/people/car-owners/",
            "/dashboard/people/staff/",
        ):
            response = self.client.get(path)
            self.assertEqual(response.status_code, 200)
            self.assertContains(response, "/api/people/users/0/mobiles/")
            self.assertContains(response, "/api/people/users/0/addresses/")
            self.assertContains(response, "logistics/admin/js/user_contacts.js")
            self.assertContains(response, 'id="modalUserContacts"')

    def test_non_staff_user_cannot_access_contacts(self):
        self.user.is_staff = False
        self.user.save(update_fields=["is_staff"])

        response = self.client.get("/api/people/users/1/mobiles/")

        self.assertEqual(response.status_code, 403)

    @patch(
        "logistics.views.user_contacts_api_views."
        "user_contacts_service.add_user_mobile"
    )
    def test_add_mobile_validates_and_returns_created_contact(self, add_mobile):
        add_mobile.return_value = {
            "user_id": 12,
            "mobile": "70000000",
            "is_primary": True,
        }

        response = self.client.post(
            "/api/people/users/12/mobiles/",
            data=json.dumps({"mobile": "70000000", "is_primary": True}),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 201)
        add_mobile.assert_called_once_with(12, "70000000", True)

    @patch(
        "logistics.views.user_contacts_api_views."
        "user_contacts_service.add_user_address"
    )
    def test_add_address_rejects_non_boolean_primary_flag(self, add_address):
        response = self.client.post(
            "/api/people/users/12/addresses/",
            data=json.dumps({"address": "Main Street", "is_primary": 1}),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 400)
        add_address.assert_not_called()

    @patch(
        "logistics.views.user_contacts_api_views."
        "user_contacts_service.delete_user_address",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se encontró la dirección activa indicada. "
            "(52008) (SQLExecDirectW)",
        ),
    )
    def test_missing_address_maps_to_http_404(self, delete_address):
        response = self.client.delete(
            "/api/people/users/12/addresses/",
            data=json.dumps({"address": "Missing Address"}),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.json()["code"], 52008)
        delete_address.assert_called_once_with(12, "Missing Address")


class CustomersServiceTests(TestCase):
    @patch("logistics.services.customers_service.execute_result_sets")
    def test_customer_detail_maps_all_four_result_sets(self, execute):
        execute.return_value = [
            [{"customer_id": 17, "full_name": "Customer"}],
            [{"mobile": "70000000", "is_primary": True}],
            [{"address": "Main Street", "is_primary": True}],
            [{"service_id": 91}],
        ]

        result = customers_service.get_customer(17)

        execute.assert_called_once_with(
            "EXEC dbo.sp_customer_get_by_id @customer_id=%s",
            [17],
        )
        self.assertEqual(result["customer"]["customer_id"], 17)
        self.assertEqual(result["mobiles"], execute.return_value[1])
        self.assertEqual(result["addresses"], execute.return_value[2])
        self.assertEqual(result["services"], execute.return_value[3])

    @patch("logistics.services.customers_service.execute_single_row")
    def test_customer_create_binds_all_fields(self, execute):
        execute.return_value = {"customer_id": 17}

        result = customers_service.create_customer(
            first_name="Ada",
            last_name="Lovelace",
            ci="123456 SC",
            email="ada@example.test",
            primary_mobile="70000000",
            secondary_mobile=None,
            address="Main Street",
        )

        self.assertEqual(
            execute.call_args.args[1],
            [
                "Ada",
                "Lovelace",
                "123456 SC",
                "ada@example.test",
                "70000000",
                None,
                "Main Street",
            ],
        )
        self.assertEqual(result, {"customer_id": 17})

    def test_detail_requires_expected_result_set_shape(self):
        with patch(
            "logistics.services.customers_service.execute_result_sets",
            return_value=[[{"customer_id": 17}]],
        ):
            with self.assertRaises(customers_service.SqlResultShapeError):
                customers_service.get_customer(17)


class CustomersApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="customers-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_customers_template_exposes_api_urls_and_scripts(self):
        response = self.client.get("/dashboard/people/customers/")

        self.assertEqual(response.status_code, 200)
        for endpoint in (
            "/api/people/customers/",
            "/api/people/customers/kpis/",
            "/api/people/customers/0/",
            "/api/people/users/0/mobiles/",
            "/api/people/users/0/addresses/",
        ):
            self.assertContains(response, endpoint)
        self.assertContains(response, "logistics/admin/js/user_contacts.js")
        self.assertContains(response, "logistics/admin/js/customers.js")
        self.assertContains(response, 'name="csrfmiddlewaretoken"')

    @patch(
        "logistics.views.customers_api_views.customers_service.create_customer"
    )
    def test_create_customer_returns_created_id(self, create_customer):
        create_customer.return_value = {"customer_id": 17}
        payload = {
            "first_name": "Ada",
            "last_name": "Lovelace",
            "ci": "123456 SC",
            "email": "ada@example.test",
            "primary_mobile": "70000000",
            "address": "Main Street",
        }

        response = self.client.post(
            "/api/people/customers/",
            data=json.dumps(payload),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json(), {"customer_id": 17})
        create_customer.assert_called_once()

    @patch(
        "logistics.views.customers_api_views.customers_service.create_customer"
    )
    def test_create_customer_rejects_invalid_email(self, create_customer):
        response = self.client.post(
            "/api/people/customers/",
            data=json.dumps({
                "first_name": "Ada",
                "ci": "123456 SC",
                "email": "not-an-email",
                "primary_mobile": "70000000",
                "address": "Main Street",
            }),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 400)
        create_customer.assert_not_called()

    @patch(
        "logistics.views.customers_api_views.customers_service.delete_customer",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se puede dar de baja un cliente con servicios "
            "en curso. (52018) (SQLExecDirectW)",
        ),
    )
    def test_customer_with_active_services_maps_to_http_409(self, delete_customer):
        response = self.client.delete("/api/people/customers/17/")

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["code"], 52018)
        delete_customer.assert_called_once_with(17)

    @patch(
        "logistics.views.customers_api_views.customers_service.list_customers"
    )
    def test_non_staff_cannot_read_customer_directory(self, list_customers):
        self.client.logout()
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nonstaff-customer-test",
            password="test-password",
        )
        self.client.force_login(user)

        response = self.client.get("/api/people/customers/")

        self.assertEqual(response.status_code, 403)
        list_customers.assert_not_called()


class DriversServiceTests(TestCase):
    @patch("logistics.services.drivers_service.execute_result_sets")
    def test_driver_detail_maps_profile_and_contact_result_sets(self, execute):
        execute.return_value = [
            [{"driver_id": 17, "license": "A-123"}],
            [{"mobile": "70000000", "is_primary": True}],
            [{"address": "Main Street", "is_primary": True}],
        ]

        result = drivers_service.get_driver(17)

        execute.assert_called_once_with(
            "EXEC dbo.sp_driver_get_by_id @driver_id=%s",
            [17],
        )
        self.assertEqual(result["driver"]["driver_id"], 17)
        self.assertEqual(result["mobiles"], execute.return_value[1])
        self.assertEqual(result["addresses"], execute.return_value[2])

    @patch("logistics.services.drivers_service.execute_single_row")
    def test_driver_create_binds_all_fields(self, execute):
        execute.return_value = {"driver_id": 17}

        result = drivers_service.create_driver(
            first_name="Ada",
            last_name="Lovelace",
            ci="123456 SC",
            email="ada@example.test",
            license="A-123",
            primary_mobile="70000000",
            address="Main Street",
            car_plate="1234ABC",
        )

        self.assertEqual(
            execute.call_args.args[1],
            [
                "Ada",
                "Lovelace",
                "123456 SC",
                "ada@example.test",
                "A-123",
                "70000000",
                "Main Street",
                "1234ABC",
            ],
        )
        self.assertEqual(result, {"driver_id": 17})

    def test_driver_detail_rejects_unexpected_result_set_shape(self):
        with patch(
            "logistics.services.drivers_service.execute_result_sets",
            return_value=[[{"driver_id": 17}]],
        ):
            with self.assertRaises(drivers_service.SqlResultShapeError):
                drivers_service.get_driver(17)


class DriversApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="drivers-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_drivers_template_exposes_api_urls_and_scripts(self):
        response = self.client.get("/dashboard/people/drivers/")

        self.assertEqual(response.status_code, 200)
        for endpoint in (
            "/api/people/drivers/",
            "/api/people/drivers/kpis/",
            "/api/people/drivers/cars/unassigned/",
            "/api/people/drivers/0/",
            "/api/fleet/cars/__PLATE__/assign-driver/",
            "/api/people/users/0/mobiles/",
            "/api/people/users/0/addresses/",
        ):
            self.assertContains(response, endpoint)
        self.assertContains(response, "logistics/admin/js/user_contacts.js")
        self.assertContains(response, "logistics/admin/js/drivers.js")
        self.assertContains(response, 'name="csrfmiddlewaretoken"')

    @patch(
        "logistics.views.drivers_api_views.drivers_service.create_driver"
    )
    def test_create_driver_returns_created_id(self, create_driver):
        create_driver.return_value = {"driver_id": 17}
        payload = {
            "first_name": "Ada",
            "last_name": "Lovelace",
            "ci": "123456 SC",
            "email": "ada@example.test",
            "license": "A-123",
            "primary_mobile": "70000000",
            "address": "Main Street",
            "car_plate": "1234ABC",
        }

        response = self.client.post(
            "/api/people/drivers/",
            data=json.dumps(payload),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json(), {"driver_id": 17})
        create_driver.assert_called_once()

    @patch(
        "logistics.views.drivers_api_views.drivers_service.delete_driver",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se puede dar de baja un conductor con servicios "
            "asignados o en tránsito. (52027) (SQLExecDirectW)",
        ),
    )
    def test_driver_with_active_services_maps_to_http_409(self, delete_driver):
        response = self.client.delete("/api/people/drivers/17/")

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["code"], 52027)
        delete_driver.assert_called_once_with(17)

    @patch(
        "logistics.views.drivers_api_views.drivers_service.list_drivers"
    )
    def test_non_staff_cannot_read_driver_directory(self, list_drivers):
        self.client.logout()
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nonstaff-driver-test",
            password="test-password",
        )
        self.client.force_login(user)

        response = self.client.get("/api/people/drivers/")

        self.assertEqual(response.status_code, 403)
        list_drivers.assert_not_called()


class CarOwnersServiceTests(TestCase):
    @patch("logistics.services.car_owners_service.execute_result_sets")
    def test_owner_detail_maps_all_four_result_sets(self, execute):
        execute.return_value = [
            [{"car_owner_id": 17, "crpva": "CRPVA-17"}],
            [{"mobile": "70000000", "is_primary": True}],
            [{"address": "Main Street", "is_primary": True}],
            [{"plate": "1234ABC", "brand": "Volvo"}],
        ]

        result = car_owners_service.get_car_owner(17)

        execute.assert_called_once_with(
            "EXEC dbo.sp_car_owner_get_by_id @car_owner_id=%s",
            [17],
        )
        self.assertEqual(result["car_owner"]["car_owner_id"], 17)
        self.assertEqual(result["mobiles"], execute.return_value[1])
        self.assertEqual(result["addresses"], execute.return_value[2])
        self.assertEqual(result["cars"], execute.return_value[3])

    @patch("logistics.services.car_owners_service.execute_single_row")
    def test_owner_create_binds_all_fields(self, execute):
        execute.return_value = {"car_owner_id": 17}

        result = car_owners_service.create_car_owner(
            first_name="Ada",
            last_name="Lovelace",
            ci="123456 SC",
            crpva="CRPVA-17",
            email="ada@example.test",
            primary_mobile="70000000",
            secondary_mobile="70000001",
            address="Main Street",
        )

        self.assertEqual(
            execute.call_args.args[1],
            [
                "Ada",
                "Lovelace",
                "123456 SC",
                "CRPVA-17",
                "ada@example.test",
                "70000000",
                "70000001",
                "Main Street",
            ],
        )
        self.assertEqual(result, {"car_owner_id": 17})

    def test_owner_detail_rejects_unexpected_result_set_shape(self):
        with patch(
            "logistics.services.car_owners_service.execute_result_sets",
            return_value=[[{"car_owner_id": 17}]],
        ):
            with self.assertRaises(car_owners_service.SqlResultShapeError):
                car_owners_service.get_car_owner(17)


class CarOwnersApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="car-owners-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_owner_page_exposes_api_urls_and_client_script(self):
        response = self.client.get("/dashboard/people/car-owners/")

        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'data-list-url="/api/people/car-owners/"')
        self.assertContains(response, 'data-kpis-url="/api/people/car-owners/kpis/"')
        self.assertContains(
            response,
            "/static/logistics/admin/js/car_owners.js",
        )

    @patch(
        "logistics.views.car_owners_api_views."
        "car_owners_service.delete_car_owner",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se puede dar de baja al propietario mientras "
            "tenga camiones activos asociados. (52036) (SQLExecDirectW)",
        ),
    )
    def test_owner_with_active_cars_maps_to_http_409(self, delete_owner):
        response = self.client.delete("/api/people/car-owners/17/")

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["code"], 52036)
        delete_owner.assert_called_once_with(17)

    @patch(
        "logistics.views.car_owners_api_views."
        "car_owners_service.list_car_owners"
    )
    def test_non_staff_cannot_read_owner_directory(self, list_owners):
        self.client.logout()
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nonstaff-car-owner-test",
            password="test-password",
        )
        self.client.force_login(user)

        response = self.client.get("/api/people/car-owners/")

        self.assertEqual(response.status_code, 403)
        list_owners.assert_not_called()


class StaffServiceTests(TestCase):
    @patch("logistics.services.staff_service.sp_get_all_nodes")
    def test_staff_node_options_reuse_existing_node_service(self, get_nodes):
        get_nodes.return_value = [{"id": 3, "city_name": "Santa Cruz"}]

        result = staff_service.list_staff_nodes()

        self.assertEqual(result, get_nodes.return_value)
        get_nodes.assert_called_once_with()

    @patch("logistics.services.staff_service.execute_single_row")
    def test_staff_create_binds_password_hash_and_role_fields(self, execute):
        execute.return_value = {"staff_id": 17}

        result = staff_service.create_staff(
            first_name="Ada",
            last_name="Lovelace",
            ci="123456 SC",
            email="ada@example.test",
            password_hash="pbkdf2_sha256$test$encoded",
            is_admin=False,
            node_id=3,
            primary_mobile="70000000",
            address="Main Street",
        )

        self.assertEqual(
            execute.call_args.args[1],
            [
                "Ada",
                "Lovelace",
                "123456 SC",
                "ada@example.test",
                "pbkdf2_sha256$test$encoded",
                False,
                3,
                "70000000",
                "Main Street",
            ],
        )
        self.assertEqual(result, {"staff_id": 17})

    def test_staff_create_rejects_non_boolean_role(self):
        with self.assertRaises(ValueError):
            staff_service.create_staff(
                first_name="Ada",
                last_name="Lovelace",
                ci="123456 SC",
                email="ada@example.test",
                password_hash="pbkdf2_sha256$test$encoded",
                is_admin="false",
                node_id=3,
                primary_mobile="70000000",
            )


class StaffApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="staff-api-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_staff_page_exposes_api_urls_and_client_script(self):
        response = self.client.get("/dashboard/people/staff/")

        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'data-list-url="/api/people/staff/"')
        self.assertContains(response, 'data-nodes-url="/api/people/staff/nodes/"')
        self.assertContains(
            response,
            "/static/logistics/admin/js/staff.js",
        )

    @patch("logistics.views.staff_api_views.staff_service.create_staff")
    def test_staff_creation_sends_django_hash_not_plain_password(
        self,
        create_staff,
    ):
        from django.contrib.auth.hashers import check_password

        create_staff.return_value = {"staff_id": 17}
        password = "Z7#pQ2!vL9@xM4"
        response = self.client.post(
            "/api/people/staff/",
            data=json.dumps({
                "first_name": "Ada",
                "last_name": "Lovelace",
                "ci": "123456 SC",
                "email": "ada@example.test",
                "password": password,
                "is_admin": True,
                "primary_mobile": "70000000",
            }),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json(), {"staff_id": 17})
        password_hash = create_staff.call_args.kwargs["password_hash"]
        self.assertNotEqual(password_hash, password)
        self.assertTrue(check_password(password, password_hash))
        self.assertIsNone(create_staff.call_args.kwargs["node_id"])

    @patch("logistics.views.staff_api_views.staff_service.create_staff")
    def test_staff_creation_rejects_invalid_role_node_pair(self, create_staff):
        response = self.client.post(
            "/api/people/staff/",
            data=json.dumps({
                "first_name": "Ada",
                "ci": "123456 SC",
                "email": "ada@example.test",
                "password": "Z7#pQ2!vL9@xM4",
                "is_admin": True,
                "node_id": 3,
                "primary_mobile": "70000000",
            }),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 400)
        create_staff.assert_not_called()

    @patch(
        "logistics.views.staff_api_views.staff_service.delete_staff",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se encontró el miembro activo del staff. "
            "(52048) (SQLExecDirectW)",
        ),
    )
    def test_missing_staff_maps_to_http_404(self, delete_staff):
        response = self.client.delete("/api/people/staff/17/")

        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.json()["code"], 52048)
        delete_staff.assert_called_once_with(17)

    @patch("logistics.views.staff_api_views.staff_service.list_staff")
    def test_non_staff_user_cannot_read_staff_directory(self, list_staff):
        self.client.logout()
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nonstaff-staff-test",
            password="test-password",
        )
        self.client.force_login(user)

        response = self.client.get("/api/people/staff/")

        self.assertEqual(response.status_code, 403)
        list_staff.assert_not_called()

    @patch("logistics.views.staff_api_views.staff_service.list_staff_nodes")
    def test_staff_node_options_endpoint(self, list_nodes):
        list_nodes.return_value = [{"id": 3, "city_name": "Santa Cruz"}]

        response = self.client.get("/api/people/staff/nodes/")

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), list_nodes.return_value)
        list_nodes.assert_called_once_with()


class CarsServiceTests(TestCase):
    @patch("logistics.services.cars_service.execute_single_row")
    def test_car_create_binds_all_fields(self, execute):
        execute.return_value = {"plate": "1234ABC"}

        result = cars_service.create_car(
            plate=" 1234ABC ",
            brand="Volvo",
            model="FM",
            color="Blue",
            capacity="10 Toneladas",
            car_owner_id=8,
            driver_id=None,
            in_maintenance=False,
        )

        self.assertEqual(
            execute.call_args.args[1],
            [
                "1234ABC",
                "Volvo",
                "FM",
                "Blue",
                "10 Toneladas",
                8,
                None,
                False,
            ],
        )
        self.assertEqual(result, {"plate": "1234ABC"})

    @patch("logistics.services.cars_service.execute_single_row")
    def test_assign_driver_binds_plate_and_driver_id(self, execute):
        execute.return_value = {"plate": "1234ABC", "driver_id": 12}

        result = cars_service.assign_car_driver("1234ABC", 12)

        execute.assert_called_once_with(
            "EXEC dbo.sp_car_assign_driver @plate=%s, @driver_id=%s",
            ["1234ABC", 12],
        )
        self.assertEqual(result, execute.return_value)

    def test_car_create_rejects_non_boolean_maintenance_flag(self):
        with self.assertRaises(ValueError):
            cars_service.create_car(
                plate="1234ABC",
                brand="Volvo",
                model="FM",
                color="Blue",
                capacity="10 Toneladas",
                car_owner_id=8,
                in_maintenance="false",
            )


class CarsApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="cars-api-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_vehicles_page_exposes_api_urls_and_client_script(self):
        response = self.client.get("/dashboard/fleet/vehicles/")

        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'data-list-url="/api/fleet/cars/"')
        self.assertContains(response, 'data-owner-options-url="/api/fleet/cars/owners/"')
        self.assertContains(response, 'data-drivers-url="/api/people/drivers/"')
        self.assertContains(
            response,
            'data-detail-url-template="/api/fleet/cars/__PLATE__/"',
        )
        self.assertContains(response, "/static/logistics/admin/js/vehicles.js")

    @patch("logistics.views.cars_api_views.cars_service.create_car")
    def test_car_creation_returns_plate(self, create_car):
        create_car.return_value = {"plate": "1234ABC"}
        response = self.client.post(
            "/api/fleet/cars/",
            data=json.dumps({
                "plate": "1234ABC",
                "brand": "Volvo",
                "model": "FM",
                "color": "Blue",
                "capacity": "10 Toneladas",
                "car_owner_id": 8,
            }),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json(), {"plate": "1234ABC"})
        self.assertFalse(create_car.call_args.kwargs["in_maintenance"])

    @patch(
        "logistics.views.cars_api_views.cars_service.assign_car_driver",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]El conductor ya está asignado a otro vehículo. "
            "(53016) (SQLExecDirectW)",
        ),
    )
    def test_driver_assigned_to_another_car_maps_to_http_409(
        self,
        assign_driver,
    ):
        response = self.client.post(
            "/api/fleet/cars/1234ABC/assign-driver/",
            data=json.dumps({"driver_id": 12}),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["code"], 53016)
        assign_driver.assert_called_once_with("1234ABC", 12)

    @patch("logistics.views.cars_api_views.cars_service.list_cars")
    def test_non_staff_cannot_read_car_directory(self, list_cars):
        self.client.logout()
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nonstaff-cars-test",
            password="test-password",
        )
        self.client.force_login(user)

        response = self.client.get("/api/fleet/cars/")

        self.assertEqual(response.status_code, 403)
        list_cars.assert_not_called()


class ZonesServiceTests(TestCase):
    @patch("logistics.services.zones_service.execute_single_row")
    def test_zone_create_binds_all_fields(self, execute):
        execute.return_value = {"zone_id": 25}

        result = zones_service.create_zone(
            zone_name="  Central ",
            coverage_type_id=2,
            description=" Urban core ",
            base_fare="12.50",
            latitude="-17.78",
            longitude="-63.18",
        )

        self.assertEqual(
            execute.call_args.args[1],
            [
                "Central",
                2,
                "Urban core",
                Decimal("12.50"),
                "-17.78",
                "-63.18",
            ],
        )
        self.assertEqual(result, {"zone_id": 25})

    @patch("logistics.services.zones_service.execute_single_result_set")
    def test_coverage_type_options_use_active_catalog_rows(self, execute):
        execute.return_value = [
            {"coverage_type_id": 1, "coverage_type": "Anillo"}
        ]

        result = zones_service.list_coverage_types()

        execute.assert_called_once_with(
            "SELECT id AS coverage_type_id, description AS coverage_type "
            "FROM dbo.coverage_type WHERE deleted_at IS NULL "
            "ORDER BY description, id"
        )
        self.assertEqual(result, execute.return_value)

    def test_zone_base_fare_rejects_out_of_range_values(self):
        with self.assertRaises(ValueError):
            zones_service.create_zone(
                zone_name="Central",
                coverage_type_id=2,
                description="Urban core",
                base_fare="-0.01",
            )

        with self.assertRaises(ValueError):
            zones_service.create_zone(
                zone_name="Central",
                coverage_type_id=2,
                description="Urban core",
                base_fare="1.001",
            )


class ZonesApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="zones-api-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_zones_page_exposes_api_urls_and_client_script(self):
        response = self.client.get("/dashboard/geography/zones/")

        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'data-list-url="/api/geography/zones/"')
        self.assertContains(response, 'data-kpis-url="/api/geography/zones/kpis/"')
        self.assertContains(
            response,
            'data-coverage-types-url="/api/geography/zones/coverage-types/"',
        )
        self.assertContains(
            response,
            'data-detail-url-template="/api/geography/zones/0/"',
        )
        self.assertContains(response, "/static/logistics/admin/js/zones.js")
        self.assertNotContains(response, "28 fletes")

    @patch("logistics.views.zones_api_views.zones_service.create_zone")
    def test_zone_creation_returns_created_id(self, create_zone):
        create_zone.return_value = {"zone_id": 25}
        response = self.client.post(
            "/api/geography/zones/",
            data=json.dumps({
                "zone_name": "Central",
                "coverage_type_id": 2,
                "description": "Urban core",
                "base_fare": "12.50",
            }),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json(), {"zone_id": 25})
        create_zone.assert_called_once()

    @patch(
        "logistics.views.zones_api_views.zones_service.delete_zone",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se puede dar de baja una zona con servicios "
            "abiertos. (54007) (SQLExecDirectW)",
        ),
    )
    def test_zone_with_open_services_maps_to_http_409(self, delete_zone):
        response = self.client.delete("/api/geography/zones/25/")

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()["code"], 54007)
        delete_zone.assert_called_once_with(25)

    @patch("logistics.views.zones_api_views.zones_service.list_zones")
    def test_non_staff_cannot_read_zone_directory(self, list_zones):
        self.client.logout()
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nonstaff-zones-test",
            password="test-password",
        )
        self.client.force_login(user)

        response = self.client.get("/api/geography/zones/")

        self.assertEqual(response.status_code, 403)
        list_zones.assert_not_called()


class NodesServiceTests(TestCase):
    @patch("logistics.services.nodes_service.sp_create_node")
    def test_node_create_uses_identity_generated_by_sql(self, create_node):
        create_node.return_value = {"node_id": 121}

        result = nodes_service.create_node(
            city_name="  Santa Cruz  ",
            state=" Santa Cruz ",
            latitude="-17.7833",
            longitude="-63.1821",
            listed=True,
        )

        create_node.assert_called_once_with(
            "Santa Cruz",
            "Santa Cruz",
            -17.7833,
            -63.1821,
            True,
        )
        self.assertEqual(result, {"node_id": 121})

    @patch("logistics.services.nodes_service.execute_single_row")
    def test_node_update_binds_coordinates_and_id(self, execute):
        execute.return_value = {"node_id": 4}

        result = nodes_service.update_node(
            4,
            "Montero",
            "Santa Cruz",
            -17.3333,
            -63.25,
        )

        execute.assert_called_once_with(
            "EXEC dbo.sp_node_update "
            "@id=%s, @city_name=%s, @state=%s, @latitude=%s, @longitude=%s",
            [4, "Montero", "Santa Cruz", -17.3333, -63.25],
        )
        self.assertEqual(result, {"node_id": 4})

    @patch("logistics.services.nodes_service.execute_single_row")
    def test_toggle_node_listed_binds_boolean(self, execute):
        execute.return_value = {"node_id": 4, "listed": False}

        result = nodes_service.toggle_node_listed(4, False)

        execute.assert_called_once_with(
            "EXEC dbo.sp_node_toggle_listed @id=%s, @listed=%s",
            [4, False],
        )
        self.assertEqual(result, execute.return_value)

    @patch("logistics.services.nodes_service.sp_delete_node", return_value=2)
    def test_node_delete_maps_not_found_status(self, delete_node):
        with self.assertRaises(nodes_service.NodeNotFoundError):
            nodes_service.delete_node(404)
        delete_node.assert_called_once_with(404)

    def test_node_create_rejects_out_of_range_coordinates(self):
        with self.assertRaises(ValueError):
            nodes_service.create_node(
                "Somewhere",
                "Santa Cruz",
                -91,
                -63,
            )

    @patch("logistics.services.nodes_service.execute_single_result_set")
    def test_listed_nodes_uses_table_valued_function(self, execute):
        execute.return_value = [{"id": 1, "listed": True}]

        result = nodes_service.list_listed_nodes()

        execute.assert_called_once_with(
            "SELECT id, city_name, state, latitude, longitude, listed "
            "FROM dbo.fn_nodes_get_listed() ORDER BY state, city_name, id"
        )
        self.assertEqual(result, execute.return_value)


class NodesApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nodes-api-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_cities_page_exposes_api_urls_and_client_script(self):
        response = self.client.get("/dashboard/geography/cities/")

        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'data-list-url="/api/geography/nodes/"')
        self.assertContains(response, 'data-kpis-url="/api/geography/nodes/kpis/"')
        self.assertContains(
            response,
            'data-detail-url-template="/api/geography/nodes/0/"',
        )
        self.assertContains(
            response,
            'data-toggle-listed-url-template="/api/geography/nodes/0/listed/"',
        )
        self.assertContains(response, "/static/logistics/admin/js/cities.js")
        self.assertNotContains(response, "Sede Principal")

    @patch("logistics.views.nodes_api_views.nodes_service.create_node")
    def test_node_creation_returns_sql_generated_id(self, create_node):
        create_node.return_value = {"node_id": 121}
        response = self.client.post(
            "/api/geography/nodes/",
            data=json.dumps({
                "city_name": "Santa Cruz",
                "state": "Santa Cruz",
                "latitude": -17.7833,
                "longitude": -63.1821,
            }),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json(), {"node_id": 121})
        self.assertFalse(create_node.call_args.kwargs["listed"])

    @patch(
        "logistics.views.nodes_api_views.nodes_service.toggle_node_listed",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se encontró la ciudad activa indicada. "
            "(54011) (SQLExecDirectW)",
        ),
    )
    def test_missing_node_for_listed_toggle_maps_to_http_404(self, toggle_node):
        response = self.client.patch(
            "/api/geography/nodes/404/listed/",
            data=json.dumps({"listed": True}),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.json()["code"], 54011)
        toggle_node.assert_called_once_with(404, True)

    @patch("logistics.views.nodes_api_views.nodes_service.list_nodes")
    def test_non_staff_cannot_read_nodes(self, list_nodes):
        self.client.logout()
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nonstaff-nodes-test",
            password="test-password",
        )
        self.client.force_login(user)

        response = self.client.get("/api/geography/nodes/")

        self.assertEqual(response.status_code, 403)
        list_nodes.assert_not_called()


class RoutesServiceTests(TestCase):
    @patch("logistics.services.routes_service.execute_single_row")
    def test_create_edge_binds_validated_values(self, execute):
        from datetime import time

        execute.return_value = {"origin_node": 1, "destination_node": 2}
        result = routes_service.create_edge(
            origin_node=1,
            destination_node=2,
            range_km="12.50",
            time_lapse=time(1, 15),
            gas_cost="7.25",
            cash_cost="3.00",
            locked_road=False,
            google_json={"directions": {"overview_polyline": "encoded"}},
        )

        self.assertEqual(
            execute.call_args.args[1],
            [
                1,
                2,
                Decimal("12.50"),
                time(1, 15),
                Decimal("7.25"),
                Decimal("3.00"),
                False,
                '{"directions":{"overview_polyline":"encoded"}}',
            ],
        )
        self.assertEqual(result, execute.return_value)

    @patch("logistics.services.routes_service.execute_single_result_set")
    def test_edge_detail_groups_route_legs_with_edge(self, execute):
        execute.return_value = [
            {
                "origin_node": 1,
                "origin_city": "A",
                "destination_node": 2,
                "destination_city": "B",
                "range_km": Decimal("12"),
                "time_lapse": "00:20:00",
                "gas_cost": Decimal("5"),
                "cash_cost": Decimal("2"),
                "total_cost": Decimal("7"),
                "locked_road": False,
                "google_json": "{}",
                "leg": "Ida",
                "route_found": True,
                "leg_range_km": Decimal("12"),
                "leg_time_lapse": "00:20:00",
                "leg_gas_cost": Decimal("5"),
                "leg_cash_cost": Decimal("2"),
                "leg_total_cost": Decimal("7"),
                "leg_locked_road": False,
            }
        ]

        result = routes_service.get_edge(1, 2)

        self.assertEqual(result["edge"]["origin_node"], 1)
        self.assertEqual(result["direct_route_costs"][0]["leg"], "Ida")
        execute.assert_called_once_with(
            "EXEC dbo.sp_edge_get @origin_node=%s, @destination_node=%s",
            [1, 2],
        )

    @patch("logistics.services.routes_service.execute_result_sets")
    def test_optimal_route_maps_summary_and_segments(self, execute):
        execute.return_value = [
            [{"origin_node": 1, "destination_node": 3, "total_cost": Decimal("9")}],
            [{"step": 1, "origin_node": 1, "destination_node": 3}],
        ]

        result = routes_service.calculate_optimal_route(1, 3, 5000)

        execute.assert_called_once_with(
            "EXEC dbo.sp_route_calculate_optimal "
            "@origin_node=%s, @destination_node=%s, @weight_grams=%s",
            [1, 3, 5000],
        )
        self.assertEqual(result["summary"], execute.return_value[0][0])
        self.assertEqual(result["segments"], execute.return_value[1])

    def test_optimal_route_rejects_bad_weight_and_same_node(self):
        with self.assertRaises(ValueError):
            routes_service.calculate_optimal_route(1, 2, 30001)
        with self.assertRaises(ValueError):
            routes_service.calculate_optimal_route(1, 1, 1000)

    def test_edge_rejects_invalid_json_and_negative_cost(self):
        from datetime import time

        with self.assertRaises(ValueError):
            routes_service.create_edge(
                1, 2, 1, time(0, 1), 0, 0, google_json="{invalid"
            )
        with self.assertRaises(ValueError):
            routes_service.create_edge(
                1, 2, 1, time(0, 1), -1, 0
            )


class RoutesApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="routes-api-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_routes_page_exposes_api_urls_and_client_script(self):
        response = self.client.get("/dashboard/geography/routes/")

        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'data-list-url="/api/geography/routes/"')
        self.assertContains(response, 'data-kpis-url="/api/geography/routes/kpis/"')
        self.assertContains(response, 'data-alerts-url="/api/geography/routes/alerts/"')
        self.assertContains(response, 'data-node-list-url="/api/geography/nodes/"')
        self.assertContains(
            response,
            'data-detail-url-template="/api/geography/routes/0/0/"',
        )
        self.assertContains(
            response,
            'data-lock-url-template="/api/geography/routes/0/0/locked/"',
        )
        self.assertContains(response, "/static/logistics/admin/js/routes.js")
        self.assertNotContains(response, "14.38 km")
        self.assertNotContains(response, "Datos sincronizados con Google Maps")

    @patch(
        "logistics.views.routes_api_views.routes_service."
        "calculate_optimal_route"
    )
    def test_calculate_route_returns_two_dataset_contract(self, calculate):
        calculate.return_value = {
            "summary": {"total_cost": "9.00"},
            "segments": [{"step": 1}],
        }
        response = self.client.post(
            "/api/geography/routes/calculate/",
            data=json.dumps({
                "origin_node": 1,
                "destination_node": 3,
                "weight_grams": 5000,
            }),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), calculate.return_value)
        calculate.assert_called_once_with(
            origin_node=1,
            destination_node=3,
            weight_grams=5000,
        )

    @patch(
        "logistics.views.routes_api_views.routes_service.create_edge"
    )
    def test_edge_creation_parses_iso_time_and_json(self, create_edge):
        create_edge.return_value = {"origin_node": 1, "destination_node": 2}
        response = self.client.post(
            "/api/geography/routes/",
            data=json.dumps({
                "origin_node": 1,
                "destination_node": 2,
                "range_km": "12.50",
                "time_lapse": "01:15:00",
                "gas_cost": "7.25",
                "cash_cost": "3.00",
                "google_json": {"directions": {}},
            }),
            content_type="application/json",
        )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json(), create_edge.return_value)
        self.assertEqual(
            create_edge.call_args.kwargs["google_json"],
            {"directions": {}},
        )

    @patch(
        "logistics.views.routes_api_views.routes_service.delete_edge",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se encontró el tramo activo indicado. "
            "(54026) (SQLExecDirectW)",
        ),
    )
    def test_missing_edge_maps_to_http_404(self, delete_edge):
        response = self.client.delete("/api/geography/routes/1/2/")

        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.json()["code"], 54026)
        delete_edge.assert_called_once_with(1, 2)

    @patch("logistics.views.routes_api_views.routes_service.list_edges")
    def test_non_staff_cannot_read_routes(self, list_edges):
        self.client.logout()
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nonstaff-routes-test",
            password="test-password",
        )
        self.client.force_login(user)

        response = self.client.get("/api/geography/routes/")

        self.assertEqual(response.status_code, 403)
        list_edges.assert_not_called()


class AuditLogServiceTests(TestCase):
    @patch("logistics.services.audit_log_service.execute_result_sets")
    def test_list_audit_events_binds_filters_and_maps_two_result_sets(
        self,
        execute,
    ):
        from_date = datetime(2026, 11, 1).date()
        to_date = datetime(2026, 11, 28).date()
        execute.return_value = [
            [{"total_records": 12}],
            [{"id": 8, "event_type": "TRIGGER"}],
        ]

        result = audit_log_service.list_audit_events(
            from_date=from_date,
            to_date=to_date,
            event_type="TRIGGER",
            actor_name=" staff ",
            page_number=2,
            page_size=5,
        )

        execute.assert_called_once_with(
            "EXEC dbo.sp_audit_log_list "
            "@from_date=%s, @to_date=%s, @event_type=%s, @actor_name=%s, "
            "@page_number=%s, @page_size=%s",
            [from_date, to_date, "TRIGGER", "staff", 2, 5],
        )
        self.assertEqual(result["total_records"], 12)
        self.assertEqual(result["results"], execute.return_value[1])

    @patch(
        "logistics.services.audit_log_service.execute_result_sets",
        return_value=[[{"total_records": 0}]],
    )
    def test_list_audit_events_rejects_unexpected_result_set_count(
        self,
        execute,
    ):
        with self.assertRaises(sql_result_service.SqlResultShapeError):
            audit_log_service.list_audit_events()

        execute.assert_called_once()

    @patch("logistics.services.audit_log_service.execute_result_sets")
    def test_kpis_maps_global_row_and_event_distribution(self, execute):
        execute.return_value = [
            [{"events_today": 4, "active_sessions": 2}],
            [{"event_type": "TRIGGER", "event_count": 3}],
        ]

        result = audit_log_service.get_audit_log_kpis()

        execute.assert_called_once_with(
            "EXEC dbo.sp_audit_log_get_kpis"
        )
        self.assertEqual(result["kpis"], execute.return_value[0][0])
        self.assertEqual(result["event_types"], execute.return_value[1])

    @patch("logistics.services.audit_log_service.execute_single_result_set")
    def test_user_list_uses_database_procedure(self, execute):
        execute.return_value = [{"actor_name": "staff"}]

        result = audit_log_service.list_audit_log_users()

        execute.assert_called_once_with("EXEC dbo.sp_audit_log_get_users")
        self.assertEqual(result, execute.return_value)

    @patch("logistics.services.audit_log_service.execute_single_result_set")
    @patch("logistics.services.audit_log_service.execute_single_row")
    def test_detail_and_export_use_parameterized_procedures(
        self,
        execute_single_row,
        execute_single_result_set,
    ):
        execute_single_row.return_value = {"id": 21}
        execute_single_result_set.return_value = [{"id": 21}]

        detail = audit_log_service.get_audit_event(21)
        execute_single_row.assert_called_once_with(
            "EXEC dbo.sp_audit_log_get_by_id @audit_log_id=%s",
            [21],
        )

        from_date = datetime(2026, 11, 1).date()
        to_date = datetime(2026, 11, 28).date()
        audit_log_service.export_audit_events(
            from_date=from_date,
            to_date=to_date,
            event_type="ALL",
            actor_name=" staff ",
        )
        execute_single_result_set.assert_called_once_with(
            "EXEC dbo.sp_audit_log_export_data "
            "@from_date=%s, @to_date=%s, @event_type=%s, @actor_name=%s",
            [from_date, to_date, "ALL", "staff"],
        )
        self.assertEqual(detail, {"id": 21})

    @patch("logistics.services.audit_log_service.execute_single_row")
    def test_record_event_sends_sanitized_json_as_sql_parameters(self, execute):
        execute.return_value = {"audit_log_id": 33}

        result = audit_log_service.record_audit_event(
            " ERROR ",
            action_name=" Request failed ",
            is_critical=True,
            context_json={"safe": True},
            old_values={"name": "before"},
        )

        execute.assert_called_once_with(
            "EXEC dbo.sp_audit_log_record_event "
            "@event_type=%s, @action_name=%s, @table_name=%s, @operation=%s, "
            "@row_id=%s, @result_status=%s, @is_critical=%s, "
            "@actor_name=%s, @actor_id=%s, @ip_address=%s, "
            "@context_json=%s, @trigger_chain=%s, @old_values=%s, "
            "@new_values=%s",
            [
                "ERROR",
                "Request failed",
                None,
                None,
                None,
                "OK",
                True,
                None,
                None,
                None,
                '{"safe":true}',
                None,
                '{"name":"before"}',
                None,
            ],
        )
        self.assertEqual(result, {"audit_log_id": 33})

    def test_audit_filters_and_event_values_are_validated(self):
        with self.assertRaises(ValueError):
            audit_log_service.list_audit_events(
                from_date=datetime(2026, 11, 29).date(),
                to_date=datetime(2026, 11, 28).date(),
            )
        with self.assertRaises(ValueError):
            audit_log_service.list_audit_events(page_size=501)
        with self.assertRaises(ValueError):
            audit_log_service.get_audit_event(True)
        with self.assertRaises(ValueError):
            audit_log_service.record_audit_event(
                "ERROR",
                context_json={"invalid": float("nan")},
            )


class AuditLogApiTests(TestCase):
    def setUp(self):
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="audit-api-test",
            password="test-password",
            is_staff=True,
        )
        self.client.force_login(user)

    def test_audit_log_template_exposes_real_api_urls(self):
        response = self.client.get("/dashboard/system/audit-log/")

        self.assertEqual(response.status_code, 200)
        for endpoint in (
            "/api/system/audit-log/",
            "/api/system/audit-log/kpis/",
            "/api/system/audit-log/users/",
            "/api/system/audit-log/export/",
        ):
            self.assertContains(response, endpoint)
        self.assertContains(response, "logistics/admin/js/audit_log.js")
        self.assertNotContains(response, "1,248")
        self.assertNotContains(response, "18/11/2026")

    @patch("logistics.views.audit_log_api_views.audit_log_service.list_audit_events")
    def test_list_endpoint_parses_filters_and_returns_pagination(
        self,
        list_events,
    ):
        list_events.return_value = {
            "total_records": 1,
            "results": [{"id": 7, "event_type": "TRIGGER"}],
        }

        response = self.client.get(
            "/api/system/audit-log/"
            "?from_date=2026-11-01&to_date=2026-11-28"
            "&event_type=TRIGGER&actor_name=staff&page_number=2&page_size=5"
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), list_events.return_value)
        self.assertEqual(list_events.call_args.kwargs["page_number"], 2)
        self.assertEqual(list_events.call_args.kwargs["page_size"], 5)

    @patch("logistics.views.audit_log_api_views.audit_log_service.get_audit_log_kpis")
    @patch("logistics.views.audit_log_api_views.audit_log_service.list_audit_log_users")
    def test_kpis_and_user_endpoints(self, list_users, get_kpis):
        get_kpis.return_value = {"kpis": {"events_today": 4}, "event_types": []}
        list_users.return_value = [{"actor_name": "staff"}]

        kpis_response = self.client.get("/api/system/audit-log/kpis/")
        users_response = self.client.get("/api/system/audit-log/users/")

        self.assertEqual(kpis_response.status_code, 200)
        self.assertEqual(kpis_response.json(), get_kpis.return_value)
        self.assertEqual(users_response.status_code, 200)
        self.assertEqual(users_response.json(), list_users.return_value)

    @patch(
        "logistics.views.audit_log_api_views.audit_log_service.get_audit_event",
        side_effect=ProgrammingError(
            "42000",
            "[42000] [Microsoft][ODBC Driver 18 for SQL Server]"
            "[SQL Server]No se encontró el evento de auditoría indicado. "
            "(57005) (SQLExecDirectW)",
        ),
    )
    def test_missing_audit_event_maps_to_http_404(self, get_event):
        response = self.client.get("/api/system/audit-log/999999/")

        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.json()["code"], 57005)
        get_event.assert_called_once_with(999999)

    @patch(
        "logistics.views.audit_log_api_views.audit_log_service.list_audit_events"
    )
    def test_non_staff_cannot_read_audit_data(self, list_events):
        self.client.logout()
        from django.contrib.auth import get_user_model

        user = get_user_model().objects.create_user(
            username="nonstaff-audit-test",
            password="test-password",
        )
        self.client.force_login(user)

        response = self.client.get("/api/system/audit-log/")

        self.assertEqual(response.status_code, 403)
        list_events.assert_not_called()

    @patch(
        "logistics.views.audit_log_api_views.audit_log_service.export_audit_events"
    )
    def test_exports_all_supported_formats_and_safe_spreadsheet_values(
        self,
        export_events,
    ):
        export_events.return_value = [{
            "id": 1,
            "changed_at": datetime(2026, 11, 28, 12, 0),
            "event_type": "AUTH",
            "action_name": "login",
            "actor_name": "=HYPERLINK(\"bad\")",
            "is_critical": False,
            "context_json": "{}",
        }]

        for export_format in ("csv", "xlsx", "json", "pdf"):
            response = self.client.get(
                "/api/system/audit-log/export/",
                {"format": export_format},
            )

            self.assertEqual(response.status_code, 200)
            self.assertIn(
                'filename="audit-log.{}"'.format(export_format),
                response["Content-Disposition"],
            )
            if export_format == "csv":
                self.assertIn(
                    "'=HYPERLINK",
                    response.content.decode("utf-8-sig"),
                )
            elif export_format == "xlsx":
                from io import BytesIO
                from openpyxl import load_workbook

                workbook = load_workbook(
                    BytesIO(response.content),
                    read_only=True,
                )
                self.assertEqual(
                    workbook.active["H2"].value,
                    "'=HYPERLINK(\"bad\")",
                )
            elif export_format == "json":
                self.assertEqual(
                    json.loads(response.content)[0]["actor_name"],
                    '=HYPERLINK("bad")',
                )
            else:
                self.assertTrue(response.content.startswith(b"%PDF-"))

    @patch(
        "logistics.views.audit_log_api_views.audit_log_service.export_audit_events"
    )
    def test_export_rejects_unsupported_format_before_query(self, export_events):
        response = self.client.get(
            "/api/system/audit-log/export/?format=doc"
        )

        self.assertEqual(response.status_code, 400)
        export_events.assert_not_called()