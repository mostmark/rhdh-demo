package ${{values.java_package_name}};

import static io.restassured.RestAssured.given;
import static org.hamcrest.Matchers.equalTo;
import static org.hamcrest.Matchers.notNullValue;

import org.junit.jupiter.api.Test;

import io.quarkus.test.junit.QuarkusTest;

@QuarkusTest
class ItemResourceTest {

    @Test
    void createAndRead() {
        int id = given().contentType("application/json").body("{\"name\":\"Pen\"}")
                .when().post("/api/items")
                .then().statusCode(201).body("id", notNullValue())
                .extract().path("id");
        given().when().get("/api/items/" + id)
                .then().statusCode(200).body("name", equalTo("Pen"));
    }

    @Test
    void rejectsEmptyName() {
        given().contentType("application/json").body("{\"name\":\"\"}")
                .when().post("/api/items")
                .then().statusCode(400);
    }

    @Test
    void unknownItem() {
        given().when().get("/api/items/999999").then().statusCode(404);
    }
}
