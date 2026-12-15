package org.example.boardgame.common.exception;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.servlet.ModelAndView;

import java.util.Map;

@ControllerAdvice
public class GlobalExceptionHandler {

    private static final Logger log = LoggerFactory.getLogger(GlobalExceptionHandler.class);
    private static final String ERROR_VIEW = "error";

    @ExceptionHandler(NotFoundException.class)
    public ModelAndView notFound(NotFoundException e) {
        log.debug("Not found: {}", e.getMessage());
        return errorPage(HttpStatus.NOT_FOUND);
    }

    @ExceptionHandler(RuleViolationException.class)
    public ModelAndView ruleViolation(RuleViolationException e) {
        log.warn("Unhandled rule violation: {}", e.getMessage());
        return errorPage(HttpStatus.CONFLICT);
    }

    private static ModelAndView errorPage(HttpStatus status) {
        return new ModelAndView(ERROR_VIEW, Map.of("status", status.value()), status);
    }
}
