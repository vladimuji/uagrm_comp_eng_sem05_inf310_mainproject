"""
Module: ml_agent.py
Subject: INF310 - Data Structures II
Description: Builds a dataset from Minimax games and 
             trains a DecisionTreeClassifier to imitate it.
"""

import random
import pandas as pd

from datastructures.game.game_model import GameModel
from datastructures.game.minimax_agent import MinimaxAgent
from sklearn.model_selection import train_test_split
from sklearn.tree import DecisionTreeClassifier, export_text

FEATURES = [f"c{i}" for i in range(9)]
COLUMNS = FEATURES + ["move"]


def generate_dataset(n_games=1000):
    """Minimax (O) vs random player (X).
    Each row = 9 features (X=1, O=-1, empty=0) + label (cell 0..8
    chosen by Minimax). Only positions where O has to move."""
    agent = MinimaxAgent("O", "X")
    cache = {}  # board string -> best cell, avoids recomputing Minimax
    rows = []

    for _ in range(n_games):
        model = GameModel()
        while not model.is_game_over():
            model.make_move(random.choice(model.get_available_moves()), "X")
            if model.is_game_over():
                break

            key = model.to_string()
            if key not in cache:
                move = agent.get_best_move(model)
                cache[key] = move[0] * 3 + move[1]
            cell = cache[key]

            rows.append(model.to_features() + [cell])
            model.make_move((cell // 3, cell % 3), "O")

    return rows

def build_dataframe(rows):
    """Rows -> DataFrame. Duplicated boards are removed so the test
    set does not contain positions already seen in training."""
    return pd.DataFrame(rows, columns=COLUMNS).drop_duplicates()


def train_model(df):
    """Returns (trained tree, accuracy on unseen positions)."""
    x_train, x_test, y_train, y_test = train_test_split(
        df[FEATURES], df["move"], test_size=0.2, random_state=42
    )
    tree = DecisionTreeClassifier(random_state=42)
    tree.fit(x_train, y_train)
    return tree, tree.score(x_test, y_test)


def show_rules(tree, max_depth=3):
    return export_text(tree, feature_names=FEATURES, max_depth=max_depth)


class MLAgent:
    """Plays O using the trained tree instead of searching."""

    def __init__(self, n_games=1000):
        self.tree, self.accuracy = train_model(
            build_dataframe(generate_dataset(n_games))
        )

    def get_best_move(self, model):
        moves = model.get_available_moves()
        if not moves:
            return None
        x = pd.DataFrame([model.to_features()], columns=FEATURES) # Convierte el tablero en una fila con 9 valires
        cell = int(self.tree.predict(x)[0]) # pide al arbol que prediga qué casilla elegir
        move = (cell // 3, cell % 3)
        # the tree can predict a taken cell on boards it never saw
        return move if move in moves else moves[0]

    def get_move_with_explanation(self, model):
        moves = model.get_available_moves()
        if not moves:
            return None, None

        x = pd.DataFrame([model.to_features()], columns=FEATURES)
        predicted_cell = int(self.tree.predict(x)[0])
        predicted_move = (predicted_cell // 3, predicted_cell % 3)
        # the tree can predict a taken cell on boards it never saw
        move = predicted_move if predicted_move in moves else moves[0]

        tree_structure = self.tree.tree_
        path_nodes = self.tree.decision_path(x).indices
        tree_viz = self.serialize_tree_for_viz(x, path_nodes, max_depth=4)
        path = []
        for node_id in path_nodes:
            feature_index = tree_structure.feature[node_id]
            if feature_index < 0:
                continue

            value = float(x.iloc[0, feature_index])
            threshold = float(tree_structure.threshold[node_id])
            path.append({
                "cell": int(feature_index) + 1,
                "value": int(value),
                "threshold": round(threshold, 3),
                "went_left": bool(value <= threshold),
            })

        # explanation = {
        #     "selected_cell": move[0] * 3 + move[1] + 1,
        #     "predicted_cell": predicted_cell + 1,
        #     "fallback_used": move != predicted_move,
        #     "accuracy": float(self.accuracy),
        #     "path": path,
        # }
        explanation = {
            "selected_cell": move[0] * 3 + move[1] + 1,
            "predicted_cell": predicted_cell + 1,
            "fallback_used": move != predicted_move,
            "accuracy": float(self.accuracy),
            "path": path,
            "path_node_ids": [int(n) for n in path_nodes],
            "tree_viz": tree_viz,
        }
        return move, explanation
    

    def serialize_tree_for_viz(self, x_row, active_node_ids, max_depth=4):
        """Convierte el DecisionTreeClassifier de sklearn en nodos/aristas
        para graficar en SVG y animar paso a paso o cada 1s."""
        t = self.tree.tree_
        active_set = set(int(n) for n in active_node_ids)
        nodes = []
        edges = []

        def visit(node_id, depth, x_pos, y_pos, spread):
            if node_id < 0 or depth > max_depth:
                return

            feature_idx = int(t.feature[node_id])
            is_leaf = feature_idx < 0
            samples = int(t.n_node_samples[node_id])
            values = t.value[node_id][0]
            pred_cell = int(values.argmax()) + 1  # casilla 1..9

            if is_leaf:
                label = f"Hoja → C{pred_cell}"
                question = f"Predice casilla {pred_cell} (muestras: {samples})"
            else:
                cell_num = feature_idx + 1
                val = int(x_row.iloc[0, feature_idx])
                thresh = round(float(t.threshold[node_id]), 2)
                label = f"C{cell_num} ≤ {thresh}"
                question = f"¿Celda {cell_num} (valor {val}) ≤ {thresh}?"

            nodes.append({
                "id": int(node_id),
                "depth": depth,
                "x": round(x_pos, 1),
                "y": round(y_pos, 1),
                "label": label,
                "question": question,
                "is_leaf": is_leaf,
                "is_active_path": int(node_id) in active_set,
                "pred_cell": pred_cell,
            })

            if not is_leaf and depth < max_depth:
                left_id = int(t.children_left[node_id])
                right_id = int(t.children_right[node_id])
                next_y = y_pos + 85
                next_spread = max(spread * 0.52, 34)

                if left_id >= 0:
                    left_x = x_pos - spread
                    edges.append({
                        "id": f"{node_id}->{left_id}",
                        "from": int(node_id),
                        "to": left_id,
                        "branch": "Sí (≤)",
                        "is_active_path": (int(node_id) in active_set) and (left_id in active_set),
                    })
                    visit(left_id, depth + 1, left_x, next_y, next_spread)

                if right_id >= 0:
                    right_x = x_pos + spread
                    edges.append({
                        "id": f"{node_id}->{right_id}",
                        "from": int(node_id),
                        "to": right_id,
                        "branch": "No (>)",
                        "is_active_path": (int(node_id) in active_set) and (right_id in active_set),
                    })
                    visit(right_id, depth + 1, right_x, next_y, next_spread)

        visit(0, depth=0, x_pos=340, y_pos=42, spread=155)
        return {"nodes": nodes, "edges": edges}