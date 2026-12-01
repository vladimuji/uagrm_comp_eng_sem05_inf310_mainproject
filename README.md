# Data Structures II (INF310) - Python Implementation

A comprehensive Python implementation of fundamental data structures, developed as part of the **INF310 - Data Structures II** course at UAGRM (Universidad Autónoma Gabriel René Moreno).

## 📋 Overview

This project provides clean, educational implementations of common data structures following **PEP8** Python coding standards. It's designed as a learning resource for understanding the internal mechanics and properties of various data structures.

## 📁 GOOGLE COLAB
- **[Google Colab where you can test and run the exercices](https://colab.research.google.com/drive/1U2pN--lMrr6kjuH7DZrutDfrbOXlNpAg?usp=sharing)**

## 📁 EXERCICES - HOMEWORK

- **[UNIDAD 0 - Retos :Ejercicios propuestos Sobre estandares y buenas practicas](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/uni_1_reto_tic_tac_toe_strategy/exercices/pep8.py)**
- **[UNIDAD 0 - Tarea sobre estandar de condificación](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/uni_1_reto_tic_tac_toe_strategy/bin_tree/binary_tree.py)**
- **[UNIDAD 1 - Reto : Implementar el ADT Arboles Binarios (Juego Tres en raya)](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/uni_1_reto_tic_tac_toe_strategy/exercices/tic_tac_toe_strategy.py)**
- **[UNIDAD 1 - Arbol binario: Implemetacion de metodos](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/uni_1_bintree_meth_implem/bin_tree/binary_tree.py)**
- **[UNIDAD 1 - Tarea : Representacion del ADT Arboles binarios de busquedas](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/unit_1_search_bintree/bin_tree/search_binary_tree.py)**
- **[UNIDAD 1 - Tarea : Implementar Árbol de Expresión para evaluar cadena infija](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/unit_1_expression_tree/bin_tree/expression_tree.py)**
- **[UNIDAD 1 - Tarea unidad 1: Implementar metodos de Arboles Binarios AVL](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/unit_1_avl_tree_implementation/bin_tree/avl_tree.py)**
- **[UNIDAD 1 - Tarea unidad 1: Crear interfaz grafica](https://inf310.vladimuji.com/trees/)**
- **[UNIDAD 1 - Arbol binario: Metodo eliminar y AVL](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/unit_1_avl_tree_implementation/bin_tree/avl_tree.py)**
- **[UNIDAD 2 - Reto Unidad 2 : Arboles M-vias](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/main/datastructures/bin_tree/mway_search_tree.py)**
- **[UNIDAD 2 - Tarea Unidad 2: Arboles Mvias](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/main/datastructures/bin_tree/mway_search_tree.py)**
- **[UNIDAD 2 - Tarea Arbol Mvias implementar todos los metodos vistos en ABB](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/main/datastructures/bin_tree/mway_search_tree.py)**

## 📁 Project Structure

```
00-code/
    ├── config/                     # Django project configuration
    │   ├── __init__.py
    │   ├── asgi.py                 # ASGI entry point for asynchronous servers
    │   ├── settings.py             # Application, database, and template settings
    │   ├── urls.py                 # Main URL routes, including the home page
    │   └── wsgi.py                 # WSGI entry point for deployment servers
    ├── datastructures/             # Data structure implementations
    │   ├── bin_tree/               # Binary tree implementations
    │   │   ├── data/               # Binary tree test data
    │   │   ├── avl_tree.py         # Self-balancing AVL tree
    │   │   ├── binary_tree.py      # BinaryNode and BinaryTree classes
    │   │   ├── bmway_tree.py       # B-way tree implementation
    │   │   ├── bplus_tree.py       # B+ tree implementation
    │   │   ├── expression_tree.py  # Tree for evaluating expressions
    │   │   ├── mway_search_tree.py # M-way search tree implementation
    │   │   └── search_binary_tree.py # Binary search tree implementation
    │   ├── data/                   # Common data structures for graphs and logistics
    │   │   ├── __init__.py
    │   │   ├── city_node.py        # City node representation
    │   │   └── route_edge.py       # Route edge representation
    │   ├── game/                   # Game logic and AI agents
    │   │   ├── game_model.py       # Game state and rules
    │   │   ├── minimax_agent.py    # Minimax-based game AI
    │   │   └── ml_agent.py         # Machine learning game agent
    │   ├── graph/                  # Graph data structure and datasets
    │   │   ├── data/               # Graph test data
    │   │   │   ├── adjacent_with_weight.py # Weighted adjacency data
    │   │   │   ├── edge.py          # Edge representation data
    │   │   │   └── union_find.py    # Union-find helper data
    │   │   ├── digraph.py          # Directed graph implementation
    │   │   ├── graph.py            # Undirected graph implementation
    │   │   ├── graph_adj_matrix.py
    │   │   ├── graph_algorithms.py # Graph algorithms (DFS, BFS, etc.)
    │   │   └── wgraph.py           # Weighted graph implementation
    │   └── heap/                   # Heap data structure
    │       ├── abstract_heap.py    # Abstract heap base class
    │       ├── i_heap.py           # Heap interface
    │       ├── max_heap.py         # Max heap implementation
    │       └── min_heap.py         # Min heap implementation
    ├── exercices/                  # Course exercises and practice projects
    │   ├── pep8.py                 # PEP8 coding standards examples
    │   ├── tic_tac_toe.py          # Tic-Tac-Toe game
    │   └── tic_tac_toe_strategy.py # Tic-Tac-Toe strategy using a binary tree
    ├── logistics/                  # Django application for the web interface
    │   ├── data/                   # Database files and test data
    │   │   ├── db/                 # Database scripts and SQL logic
    │   │   │   ├── functions/            # SQL functions for validation logic
    │   │   │   │   ├── dashboard/
    │   │   │   │   │   └── dash_functions.sql
    │   │   │   │   └── tictactoe/         # Tic-Tac-Toe SQL helper functions
    │   │   │   │       └── fn_get_winner.sql # Determines winner of a game
    │   │   │   ├── procedures/           # Stored procedures for the application
    │   │   │   │   ├── dashboard/
    │   │   │   │   │   └── dash_procedures.sql
    │   │   │   │   └── tictactoe/         # Tic-Tac-Toe procedures
    │   │   │   │       ├── sp_create_game.sql
    │   │   │   │       ├── sp_get_game.sql
    │   │   │       │       └── sp_make_move.sql
    │   │   │   ├── triggers/              # Database triggers for auditing and cleanup
    │   │   │   │   ├── dashboard/
    │   │   │   │   │   └── dash_triggers.sql
    │   │   │   │   └── tictactoe/         # Tic-Tac-Toe triggers
    │   │   │   │       └── trg_audit_game_moves.sql
    │   │   │   ├── backend-sql.md
    │   │   │   ├── DB.md
    │   │   │   ├── db_ddl.sql
    │   │   │   ├── db_dml.sql
    │   │   │   ├── demo_data.sql
    │   │   │   ├── django_auth.sql
    │   │   │   ├── logistics_mssql.sql   # MSSQL schema and data scripts
    │   │   │   ├── logistics_mssql_updated.sql
    │   │   │   ├── logistics_mysql.sql   # MySQL schema and data scripts
    │   │   │   ├── tictactoe_game.sql
    │   │   │   └── TMP.sql
    │   │   ├── edges.json          # Graph edge dataset
    │   │   ├── edges_copy.json     # Copy of graph edge dataset
    │   │   ├── nodes.json          # Graph node dataset
    │   │   └── nodes_copy.json     # Copy of graph node dataset
    │   ├── migrations/             # Database migration files
    │   │   ├── 0001_initial.py
    │   │   └── __init__.py
    │   ├── models/                 # Django ORM models
    │   │   ├── __init__.py
    │   │   ├── node.py             # Node model
    │   │   ├── route.py            # Route model
    │   │   └── user.py
    │   ├── services/               # Business logic services
    │   │   ├── audit_log_service.py
    │   │   ├── car_owners_service.py
    │   │   ├── cargo_services_service.py
    │   │   ├── cars_service.py
    │   │   ├── customers_service.py
    │   │   ├── dashboard_service.py # Admin dashboard data and metrics
    │   │   ├── drivers_service.py
    │   │   ├── game_service.py    # Game logic service
    │   │   ├── graph_service.py   # Graph service methods
    │   │   ├── heap_service.py    # Heap service methods
    │   │   ├── nodes_service.py
    │   │   ├── payments_service.py
    │   │   ├── routes_service.py
    │   │   ├── sql_game_service.py # SQL game service logic
    │   │   ├── sql_node_service.py # SQL node service logic
    │   │   ├── sql_result_service.py
    │   │   ├── staff_service.py
    │   │   ├── tree_service.py    # Tree service methods
    │   │   ├── user_contacts_service.py
    │   │   └── zones_service.py
    │   ├── static/                # Static files (CSS, JS, images)
    │   │   └── logistics/
    │   │       ├── admin/         # Admin dashboard styles, scripts, and vendor assets
    │   │       │   ├── css/
    │   │       │   │   ├── sb-admin-2.css
    │   │       │   │   └── sb-admin-2.min.css
    │   │       │   ├── img/
    │   │       │   │   ├── undraw_posting_photo.svg
    │   │       │   │   ├── undraw_profile.svg
    │   │       │   │   ├── undraw_profile_1.svg
    │   │       │   │   ├── undraw_profile_2.svg
    │   │       │   │   ├── undraw_profile_3.svg
    │   │       │   │   └── undraw_rocket.svg
    │   │       │   ├── js/
    │   │       │   │   ├── demo/
    │   │       │   │   │   ├── chart-area-demo.js
    │   │       │   │   │   ├── chart-bar-demo.js
    │   │       │   │   │   ├── chart-pie-demo.js
    │   │       │   │   │   └── datatables-demo.js
    │   │       │   │   ├── cargo_services.js
    │   │       │   │   ├── dashboard.js
    │   │       │   │   ├── sb-admin-2.js
    │   │       │   │   └── sb-admin-2.min.js
    │   │       │   └── vendor/
    │   │       ├── css/
    │   │       │   └── styles.css  # Application styles
    │   │       ├── images/
    │   │       └── js/
    │   │           └── menu.js     # Navigation menu script
    │   ├── templates/             # Django templates for views
    │   │   └── logistics/
    │   │       ├── admin/         # Admin dashboard templates
    │   │       │   ├── catalogs/
    │   │       │   │   ├── payment_methods.html
    │   │       │   │   └── service_statuses.html
    │   │       │   ├── fleet/
    │   │       │   │   └── vehicles.html
    │   │       │   ├── geography/
    │   │       │   │   ├── cities.html
    │   │       │   │   ├── route_map.html
    │   │       │   │   ├── routes.html
    │   │       │   │   └── zones.html
    │   │       │   ├── operations/
    │   │       │   │   ├── cargo_services.html
    │   │       │   │   └── payments.html
    │   │       │   ├── people/
    │   │       │   │   ├── car_owners.html
    │   │       │   │   ├── customers.html
    │   │       │   │   ├── drivers.html
    │   │       │   │   └── staff.html
    │   │       │   ├── system/
    │   │       │   │   └── audit_log.html
    │   │       │   ├── base_admin.html # Base template for the admin dashboard
    │   │       │   ├── dashboard.html # Admin dashboard page
    │   │       │   └── login.html # Admin login page
    │   │       ├── partials/
    │   │       │   └── menu.html   # Navigation menu partial
    │   │       ├── base.html       # Base template
    │   │       ├── graph_view.html # Graph visualization template
    │   │       ├── heap_view.html  # Heap visualization template
    │   │       ├── index.html      # Main project home page
    │   │       ├── map_view.html   # Map visualization template
    │   │       ├── tictactoe_view.html # Tic-Tac-Toe board template
    │   │       └── tree_view.html  # Tree visualization template
    │   ├── views/                 # Views (controllers)
    │   │   ├── __init__.py
    │   │   ├── api_views.py       # API views
    │   │   ├── audit_log_api_views.py
    │   │   ├── car_owners_api_views.py
    │   │   ├── cargo_services_api_views.py
    │   │   ├── cars_api_views.py
    │   │   ├── customers_api_views.py
    │   │   ├── dashboard_api_views.py
    │   │   ├── dashboard_views.py # Admin dashboard views
    │   │   ├── drivers_api_views.py
    │   │   ├── nodes_api_views.py
    │   │   ├── payments_api_views.py
    │   │   ├── routes_api_views.py
    │   │   ├── staff_api_views.py
    │   │   ├── system_views.py    # System-level web views
    │   │   ├── user_contacts_api_views.py
    │   │   ├── views.py           # Views that render the web pages
    │   │   └── zones_api_views.py
    │   ├── __init__.py
    │   ├── admin.py               # Django administration configuration
    │   ├── apps.py                # Application configuration
    │   ├── middleware.py
    │   ├── test_audit_context.py
    │   └── tests.py               # Application tests
    ├── .env
    ├── .env_sample               # Environment sample configuration
    ├── .gitignore
    ├── db.sqlite3
    ├── License.md                # Project license
    ├── main.py                   # Main Python entry point
    ├── manage.py                 # Django command-line utility
    ├── README.md                 # Project documentation
    └── requirements.txt          # Python project dependencies
```

## 🌳 Binary Tree Implementation

### Features
- **BinaryNode**: Represents individual nodes with data, left child, and right child
- **BinaryTree**: Base class for binary tree structure with utility methods
- **Property-based access**: Uses Python properties for clean getter/setter patterns
- **PEP8 compliant**: Follows Python style guidelines throughout

### Classes

#### BinaryNode
```python
node = BinaryNode(data=10)
node.left_child = BinaryNode(5)
node.right_child = BinaryNode(15)
```

#### BinaryTree
```python
tree = BinaryTree()
tree.root = BinaryNode(1)
```

### Methods
- `is_empty_tree()` - Check if tree has no root
- `is_leaf(node)` - Check if node has no children
- `create_node(data)` - Factory method to create new nodes
- Property-based access to tree root

## 📊 Additional Data Structures

- **Graph**: Graph traversal and manipulation algorithms
- **Heap**: Heap data structure for priority queue operations

## 🛠️ Technologies

- **Language**: Python 3.x
- **Code Style**: PEP8 compliant
- **Features**: Object-oriented design with properties and context managers

## 📚 PEP8 Standards

The project includes examples of Python best practices:
- Proper naming conventions
- Docstring formatting
- Context managers
- Type hints in documentation
- Clean code organization

See `exercices/pep8.py` for detailed examples.

## 🚀 Getting Started

### Prerequisites
- Python 3.6+

### Usage

```python
from bin_tree.BinaryTree import BinaryTree, BinaryNode

# Create a binary tree
tree = BinaryTree()

# Create nodes
root = tree.create_node(10)
tree.root = root

# Add children
root.left_child = tree.create_node(5)
root.right_child = tree.create_node(15)

# Check tree properties
print(tree.is_empty_tree())  # False
print(tree.is_leaf(root))     # False
```

## 📖 Course Information

- **Course**: INF310 - Data Structures II
- **Institution**: UAGRM (Universidad Autónoma Gabriel René Moreno)
- **Semester**: 5th Semester
- **Author**: Vladimir

## 📝 Notes

This is an educational project focused on:
- Understanding core data structure concepts
- Writing clean, maintainable Python code
- Practicing PEP8 coding standards
- Building strong fundamentals in algorithms and data structures

## 📄 License

[Commercial license available.](https://github.com/vladimuji/uagrm_comp_eng_sem05_inf310_mainproject/blob/main/License.md)

---

**Feel free to fork, study, and use this as a reference for your own data structures learning journey!**
